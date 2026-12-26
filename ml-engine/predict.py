"""Model only: reads a JSON list of descriptions on stdin, prints their categories."""
import json, sys
from pathlib import Path
from categorizer import RupaynidhiCategorizer

root = Path(__file__).resolve().parent
engine = RupaynidhiCategorizer(root / "models" / "final_svm_model.joblib",
                               root / "data" / "raw" / "indian_merchants.json",
                               root / "keyword_rules.json")
items = json.loads(sys.stdin.buffer.read().decode("utf-8"))
print(json.dumps([r["category"] for r in engine.categorize_many(items)]))
