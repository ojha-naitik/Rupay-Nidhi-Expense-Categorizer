"""Read transaction descriptions from stdin and print category names as JSON."""
import json
import sys
from pathlib import Path

from categorizer import RupaynidhiCategorizer


def main() -> int:
    try:
        raw = sys.stdin.buffer.read().decode("utf-8")
        items = json.loads(raw)
        if not isinstance(items, list) or not items:
            raise ValueError("Expected a non-empty JSON list of descriptions")
        if len(items) > 5000:
            raise ValueError("Maximum batch size is 5000 descriptions")
        if any(not isinstance(item, str) for item in items):
            raise ValueError("Every description must be a string")

        root = Path(__file__).resolve().parent
        engine = RupaynidhiCategorizer(
            root / "models" / "final_svm_model.joblib",
            root / "data" / "raw" / "indian_merchants.json",
            root / "keyword_rules.json",
        )
        categories = [
            result["category"]
            for result in engine.categorize_many(items)
        ]
        print(json.dumps(categories, ensure_ascii=False))
        return 0
    except Exception as exc:
        print(f"Prediction failed: {type(exc).__name__}: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
