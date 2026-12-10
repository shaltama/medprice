"""构建期预计算向量：把 App 导入时会用到的全部文档文本，用与手机端同一套
模型（bge-small-zh-v1.5 INT8）算好，打包成 assets/precomputed/vectors.bin。

手机端 mobile_rag_engine 的 EmbeddingService.embed() 会先查这张表，命中则跳过
ONNX 推理，导入耗时从数十分钟降到分钟级。

前置：
    dart run tool/dump_docs.dart assets/data/medical_devices.csv.gz build/precomputed/docs.jsonl

用法：
    python tools/build_precomputed_vectors.py

输出格式（小端）：
    magic   8B  "MPRVEC01"
    dim     u32
    count   u32
    count × { key 16B | scale f32 | dim × i8 }

与 Dart 侧 PrecomputedEmbeddingCache 的归一化、哈希、量化规则必须逐字一致。
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import sys
import time

import numpy as np
import onnxruntime as ort
from tokenizers import Tokenizer

MAX_TOKENS = 512          # 与 rag_engine_flutter 的 TOKENIZER_TRUNCATION_MAX_LENGTH 一致
WS = re.compile(r"[ \t\n\r\f\v\u3000]+")
HEADER = "Header Path: "


def normalize(text: str) -> str:
    if text.startswith(HEADER):
        nl = text.find("\n")
        if nl > 0:
            text = text[nl + 1:]
    return WS.sub("", text)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--docs", default="build/precomputed/docs.jsonl")
    ap.add_argument("--model", default="assets/mobile_rag/model.onnx")
    ap.add_argument("--tokenizer", default="assets/mobile_rag/tokenizer.json")
    ap.add_argument("--out", default="assets/precomputed/vectors.bin")
    ap.add_argument("--batch", type=int, default=16)
    ap.add_argument("--threads", type=int, default=max(1, (os.cpu_count() or 4) // 2))
    args = ap.parse_args()

    texts: list[str] = []
    with open(args.docs, encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if line:
                texts.append(json.loads(line)["text"])
    if not texts:
        print("docs.jsonl 为空", file=sys.stderr)
        return 1

    tok = Tokenizer.from_file(args.tokenizer)
    tok.enable_truncation(max_length=MAX_TOKENS)

    so = ort.SessionOptions()
    so.intra_op_num_threads = args.threads
    so.graph_optimization_level = ort.GraphOptimizationLevel.ORT_ENABLE_ALL
    sess = ort.InferenceSession(args.model, sess_options=so,
                                providers=["CPUExecutionProvider"])
    in_names = {i.name for i in sess.get_inputs()}
    print(f"[info] onnx inputs={sorted(in_names)} docs={len(texts)} threads={args.threads}")

    vectors: list[np.ndarray] = []
    truncated = 0
    max_len = 0
    t0 = time.time()

    for start in range(0, len(texts), args.batch):
        batch = texts[start:start + args.batch]
        encs = [tok.encode(t) for t in batch]
        lens = [len(e.ids) for e in encs]
        truncated += sum(1 for n in lens if n >= MAX_TOKENS)
        max_len = max(max_len, max(lens))
        width = max(lens)
        ids = np.zeros((len(batch), width), dtype=np.int64)
        mask = np.zeros((len(batch), width), dtype=np.int64)
        for r, e in enumerate(encs):
            n = len(e.ids)
            ids[r, :n] = e.ids
            mask[r, :n] = 1

        feeds = {"input_ids": ids, "attention_mask": mask}
        if "token_type_ids" in in_names:
            feeds["token_type_ids"] = np.zeros_like(ids)
        hidden = sess.run(None, feeds)[0]              # [B, T, 512]

        m = mask[:, :, None].astype(np.float32)
        pooled = (hidden * m).sum(axis=1) / np.clip(m.sum(axis=1), 1e-9, None)
        vectors.append(pooled.astype(np.float32))

        done = min(start + args.batch, len(texts))
        if done % (args.batch * 20) < args.batch:
            rate = done / max(1e-6, time.time() - t0)
            eta = (len(texts) - done) / max(1e-6, rate)
            print(f"[{done}/{len(texts)}] {rate:.1f} doc/s  eta {eta/60:.1f} min",
                  flush=True)

    mat = np.concatenate(vectors, axis=0)
    dim = int(mat.shape[1])
    assert dim == 512, f"维度异常：{dim}"

    scale = np.abs(mat).max(axis=1) / 127.0
    scale[scale == 0] = 1.0
    q = np.clip(np.rint(mat / scale[:, None]), -127, 127).astype(np.int8)

    os.makedirs(os.path.dirname(args.out) or ".", exist_ok=True)
    with open(args.out, "wb") as f:
        f.write(b"MPRVEC01")
        f.write(np.uint32(dim).tobytes())
        f.write(np.uint32(len(texts)).tobytes())
        for i, t in enumerate(texts):
            key = hashlib.sha256(normalize(t).encode("utf-8")).digest()[:16]
            f.write(key)
            f.write(np.float32(scale[i]).tobytes())
            f.write(q[i].tobytes())

    size = os.path.getsize(args.out)
    print(f"[done] {len(texts)} docs | dim={dim} | tokens max={max_len} "
          f"truncated={truncated} | {size/1048576:.2f} MB | "
          f"{time.time()-t0:.0f}s -> {args.out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
