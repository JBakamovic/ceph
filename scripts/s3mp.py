#!/usr/bin/env python3
"""Parallel S3 PUT/GET load. Usage: s3mp.py <endpoint> <procs> <ops_per_proc> <obj_bytes> <mode put|get|mixed>"""
import multiprocessing as mp, os, sys, time
import boto3
from botocore.config import Config
EP, P, N, SZ, MODE = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), int(sys.argv[4]), sys.argv[5]
BUCKET = "perf"
def client():
    return boto3.client("s3", endpoint_url=EP, aws_access_key_id="0555b35654ad1656d804",
        aws_secret_access_key="h7GhxuBLTrlhVUyxSPUKUV8r/2EI4ngqJxD7iBdBYLhwluN30JaT3Q==", region_name="default",
        config=Config(retries={"max_attempts": 3}, max_pool_connections=4))
def worker(w, q):
    s3, body, errs = client(), os.urandom(SZ), 0
    t0 = time.monotonic()
    for i in range(N):
        key = f"w{w}/o{i % 1000}"
        try:
            if MODE == "put" or (MODE == "mixed" and i % 2 == 0):
                s3.put_object(Bucket=BUCKET, Key=key, Body=body)
            else:
                s3.get_object(Bucket=BUCKET, Key=key)["Body"].read()
        except Exception:
            errs += 1
    q.put((time.monotonic() - t0, errs))
if __name__ == "__main__":
    s3 = client()
    try: s3.create_bucket(Bucket=BUCKET)
    except Exception: pass
    if MODE == "get":  # prefill
        body = os.urandom(SZ)
        for w in range(P):
            for i in range(min(N, 1000)): s3.put_object(Bucket=BUCKET, Key=f"w{w}/o{i}", Body=body)
    q = mp.Queue(); ps = [mp.Process(target=worker, args=(w, q)) for w in range(P)]
    t0 = time.monotonic(); [p.start() for p in ps]; [p.join() for p in ps]; wall = time.monotonic() - t0
    errs = sum(q.get()[1] for _ in ps)
    print(f"mode={MODE} procs={P} ops={P*N} size={SZ} wall={wall:.1f}s ops/s={P*N/wall:.0f} errors={errs}", flush=True)
