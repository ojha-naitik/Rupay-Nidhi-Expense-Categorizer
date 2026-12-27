
from pathlib import Path

import joblib
import numpy as np
import onnx
import onnxruntime as ort

from skl2onnx import convert_sklearn
from skl2onnx.common.data_types import StringTensorType

ROOT = Path(__file__).resolve().parent

MODEL_PATH = ROOT / "models" / "final_svm_model.joblib"
OUTPUT_PATH = ROOT / "models" / "rupaynidhi_svm_model.onnx"

print("Loading trained model...")
model = joblib.load(MODEL_PATH)

print("Converting TF-IDF + LinearSVC to ONNX...")

onnx_model = convert_sklearn(
    model,
    initial_types=[
        ("description", StringTensorType([None, 1]))
    ],
    options={id(model.steps[-1][1]): {"raw_scores": True}},
    target_opset=17
)

onnx.checker.check_model(onnx_model)

OUTPUT_PATH.parent.mkdir(parents=True, exist_ok=True)

with open(OUTPUT_PATH, "wb") as f:
    f.write(onnx_model.SerializeToString())

print("ONNX model saved:", OUTPUT_PATH)

# Verify predictions against the original model
print("\nTesting prediction consistency...")

test_texts = [
    "UPI/SWIGGY FOOD DELIVERY/12345",
    "UPI/UBER/12345",
    "ELECTRICITY BILL PAYMENT",
    "SALARY CREDITED",
    "PAID TO AMAZON"
]

expected = model.predict(test_texts)

session = ort.InferenceSession(
    str(OUTPUT_PATH),
    providers=["CPUExecutionProvider"]
)

input_name = session.get_inputs()[0].name

actual_outputs = session.run(
    None,
    {input_name: np.array(test_texts, dtype=object).reshape(-1, 1)}
)

predicted = actual_outputs[0]

for text, original, converted in zip(
    test_texts, expected, predicted
):
    print(f"\n{text}")
    print("Original:", original)
    print("ONNX:    ", converted)
    print("Match:   ", original == converted)

if np.array_equal(expected, predicted):
    print("\nSUCCESS: All predictions match!")
else:
    print("\nWARNING: Prediction mismatch detected!")
