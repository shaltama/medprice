#!/usr/bin/env python3
"""为 mobile_rag_engine 生成 model-pack.json（自定义 ONNX 嵌入模型）。

用法：
    python tools/make_model_pack.py \
        --model assets/mobile_rag/model.onnx \
        --tokenizer assets/mobile_rag/tokenizer.json \
        --dim 512 \
        --preset bge-small-zh-v1.5-int8 \
        --model-id Xenova/bge-small-zh-v1.5 \
        --revision 75c43b069aac4d136ba6bc1122f995fedcfd2781 \
        --language "Chinese, English" \
        --license mit

要求模型输入只包含 input_ids / attention_mask（可选 token_type_ids），
输出为 last_hidden_state（引擎内部做 mean pooling）。
"""
import argparse
import hashlib
import json
import os
import sys


def sha256(path: str) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--model", required=True)
    ap.add_argument("--tokenizer", required=True)
    ap.add_argument("--dim", type=int, required=True)
    ap.add_argument("--preset", default="custom-int8")
    ap.add_argument("--model-id", default="custom/model")
    ap.add_argument("--revision", default="main")
    ap.add_argument("--language", default="Chinese")
    ap.add_argument("--license", default="unknown")
    ap.add_argument("--out", default=None)
    args = ap.parse_args()

    for p in (args.model, args.tokenizer):
        if not os.path.isfile(p):
            print(f"文件不存在: {p}", file=sys.stderr)
            return 1

    # 校验 ONNX 输入节点（简单字符串探测，避免依赖 onnx 包）
    with open(args.model, "rb") as f:
        head = f.read(4 << 20)
    if b"input_ids" not in head or b"attention_mask" not in head:
        print("警告：未在模型前 4MB 中找到 input_ids/attention_mask，"
              "请确认这是 sentence-transformers 导出的 feature-extraction 模型。",
              file=sys.stderr)

    out = args.out or os.path.join(os.path.dirname(args.model), "model-pack.json")
    model_asset = "assets/mobile_rag/" + os.path.basename(args.model)
    tok_asset = "assets/mobile_rag/" + os.path.basename(args.tokenizer)

    manifest = {
        "schemaVersion": 1,
        "preset": args.preset,
        "modelId": args.model_id,
        "revision": args.revision,
        "modelAsset": model_asset,
        "tokenizerAsset": tok_asset,
        "modelSha256": sha256(args.model),
        "tokenizerSha256": sha256(args.tokenizer),
        "modelBytes": os.path.getsize(args.model),
        "tokenizerBytes": os.path.getsize(args.tokenizer),
        "architecture": "arm64",
        "embeddingDimension": args.dim,
        "license": args.license,
        "language": args.language,
    }

    with open(out, "w", encoding="utf-8") as f:
        json.dump(manifest, f, ensure_ascii=False, indent=2)
        f.write("\n")

    print(json.dumps(manifest, ensure_ascii=False, indent=2))
    print(f"\n已写入 {out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
