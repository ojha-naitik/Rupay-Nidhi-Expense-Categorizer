"""
Rupaynidhi hybrid transaction categorizer.

Priority:
1. Merchant/service matching
2. Explicit keyword rules
3. Existing scikit-learn model
4. Manual review when the SVM decision score is below the configured threshold

Expected merchant JSON: a list of merchant objects, each with:
  merchant_name: str
  aliases: list[str]
  services: [{"name": str, "category": str}, ...]
Optional:
  primary_service: str
  default_category: str

Only load model files you trust.
"""
from __future__ import annotations

import json
import re
from pathlib import Path
from typing import Any

import joblib


class RupaynidhiCategorizer:
    def __init__(
        self,
        model_path: str | Path,
        merchants_path: str | Path,
        keyword_rules_path: str | Path,
        review_threshold: float = 0.5,
    ):
        self.model_path = Path(model_path)
        self.merchants_path = Path(merchants_path)
        self.keyword_rules_path = Path(keyword_rules_path)
        self.review_threshold = review_threshold

        self.model = joblib.load(self.model_path)
        self.merchants = self._load_json(self.merchants_path)
        self.keyword_rules = self._load_json(self.keyword_rules_path)

        if not isinstance(self.merchants, list):
            raise ValueError(
                f"{self.merchants_path} must contain a JSON list of merchants."
            )
        if not isinstance(self.keyword_rules, dict):
            raise ValueError(
                f"{self.keyword_rules_path} must contain a JSON object of keyword rules."
            )

        self.merchant_mapping: dict[str, str] = {}
        self.merchant_defaults: dict[str, str] = {}
        self._build_merchant_maps()
        self.sorted_merchant_names = sorted(
            self.merchant_mapping.keys(), key=len, reverse=True
        )
        self.sorted_default_names = sorted(
            self.merchant_defaults.keys(), key=len, reverse=True
        )
        self.manual_review_transactions: list[dict[str, Any]] = []

    @staticmethod
    def _load_json(path: Path):
        if not path.exists():
            raise FileNotFoundError(f"Required file not found: {path}")
        with path.open("r", encoding="utf-8") as file:
            return json.load(file)

    @staticmethod
    def _normalise(value: str) -> str:
        value = str(value or "").upper()
        value = re.sub(r"\s+", " ", value)
        return value.strip()

    @staticmethod
    def _contains_phrase(transaction: str, phrase: str) -> bool:
        phrase = re.escape(phrase)
        return bool(
            re.search(r"(?<![A-Z0-9])" + phrase + r"(?![A-Z0-9])", transaction)
        )

    def _build_merchant_maps(self):
        for merchant in self.merchants:
            merchant_name = self._normalise(merchant.get("merchant_name", ""))
            services = merchant.get("services") or []
            aliases = [
                self._normalise(alias)
                for alias in (merchant.get("aliases") or [])
                if self._normalise(alias)
            ]

            if not merchant_name or not services:
                continue

            # Default category: explicit default, otherwise primary service,
            # otherwise first listed service (a fallback heuristic).
            default_category = merchant.get("default_category")
            primary_service = self._normalise(merchant.get("primary_service", ""))

            if not default_category and primary_service:
                for service in services:
                    if self._normalise(service.get("name", "")) == primary_service:
                        default_category = service.get("category")
                        break

            if not default_category:
                default_category = services[0].get("category")

            if default_category:
                self.merchant_defaults[merchant_name] = str(default_category)

            if len(services) == 1:
                category = services[0].get("category")
                if category:
                    for name in [merchant_name, *aliases]:
                        self.merchant_mapping[name] = str(category)
                continue

            # Multi-service merchants: map service-specific forms only.
            for service in services:
                service_name = self._normalise(service.get("name", ""))
                category = service.get("category")
                if not service_name or not category:
                    continue

                service_aliases = {
                    f"{merchant_name} {service_name}",
                    f"{merchant_name} {service_name.replace(' ', '')}",
                }

                # Only use aliases that clearly contain this service name.
                for alias in aliases:
                    if service_name in alias:
                        service_aliases.add(alias)

                for name in service_aliases:
                    self.merchant_mapping[name] = str(category)

    def _merchant_category(self, transaction: str):
        # Most-specific service phrases first.
        for merchant_phrase in self.sorted_merchant_names:
            if self._contains_phrase(transaction, merchant_phrase):
                return self.merchant_mapping[merchant_phrase], merchant_phrase

        # Then primary/default category for a bare multi-service merchant name.
        for merchant_phrase in self.sorted_default_names:
            if self._contains_phrase(transaction, merchant_phrase):
                return self.merchant_defaults[merchant_phrase], merchant_phrase

        return None, None

    def categorize(self, transaction: str) -> dict[str, Any]:
        if not isinstance(transaction, str) or not transaction.strip():
            return {
                "transaction": transaction,
                "category": "Needs Review",
                "source": "Manual Review",
                "reason": "Empty or invalid transaction description",
            }

        original = transaction.strip()
        normalized = self._normalise(original)

        # 1. Merchant database
        category, matched_merchant = self._merchant_category(normalized)
        if category:
            return {
                "transaction": original,
                "category": category,
                "source": "Merchant Database",
                "matched_merchant": matched_merchant,
            }

        # 2. Explicit keyword rules (longest phrase first)
        for keyword in sorted(self.keyword_rules, key=len, reverse=True):
            phrase = self._normalise(keyword)
            if phrase and self._contains_phrase(normalized, phrase):
                return {
                    "transaction": original,
                    "category": self.keyword_rules[keyword],
                    "source": "Keyword Rules",
                    "matched_keyword": keyword,
                }

        # 3. ML model
        try:
            prediction = self.model.predict([original])[0]
            scores = self.model.decision_function([original])
            # LinearSVC multiclass returns one score per class. This is a
            # decision margin, NOT a calibrated probability.
            score_values = scores[0] if getattr(scores, "ndim", 1) > 1 else scores
            top_score = float(max(score_values))
        except Exception as exc:
            result = {
                "transaction": original,
                "category": "Needs Review",
                "source": "Manual Review",
                "reason": f"Model prediction failed: {type(exc).__name__}: {exc}",
            }
            self.manual_review_transactions.append(result)
            return result

        if top_score < self.review_threshold:
            result = {
                "transaction": original,
                "category": "Needs Review",
                "source": "Manual Review",
                "decision_score": top_score,
            }
            self.manual_review_transactions.append(result)
            return result

        return {
            "transaction": original,
            "category": str(prediction),
            "source": "ML Model",
            "decision_score": top_score,
        }

    def categorize_many(self, transactions: list[str]) -> list[dict[str, Any]]:
        return [self.categorize(item) for item in transactions]

    def get_manual_review(self) -> list[dict[str, Any]]:
        return list(self.manual_review_transactions)

    def clear_manual_review(self):
        self.manual_review_transactions.clear()
