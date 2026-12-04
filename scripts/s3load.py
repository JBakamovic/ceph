#!/usr/bin/env python3
"""S3 workload for an ASAN/TSAN vstart RGW. Exercises a broad set of code
paths rather than throughput. Usage: s3load.py <endpoint> <rounds>"""
import os
import sys
import time
import boto3
from botocore.config import Config
from botocore.exceptions import ClientError, EndpointConnectionError

endpoint = sys.argv[1]
rounds = int(sys.argv[2]) if len(sys.argv) > 2 else 3
s3 = boto3.client(
    "s3", endpoint_url=endpoint,
    aws_access_key_id="0555b35654ad1656d804",
    aws_secret_access_key="h7GhxuBLTrlhVUyxSPUKUV8r/2EI4ngqJxD7iBdBYLhwluN30JaT3Q==",
    region_name="default",
    config=Config(retries={"max_attempts": 5}, connect_timeout=30, read_timeout=300),
)

errors = 0


def step(name, fn):
    global errors
    try:
        fn()
        print(f"ok   {name}", flush=True)
    except Exception as e:  # keep going: we want daemon coverage, not test purity
        errors += 1
        print(f"ERR  {name}: {type(e).__name__}: {e}", flush=True)


for i in range(60):  # RGW is slow to come up under sanitizers
    try:
        s3.list_buckets()
        break
    except (EndpointConnectionError, ClientError):
        time.sleep(5)

for r in range(rounds):
    b, vb = f"hunt-{r}", f"hunt-ver-{r}"
    step(f"r{r} create buckets", lambda: (s3.create_bucket(Bucket=b), s3.create_bucket(Bucket=vb)))
    # many small objects, then paged listing (exercises bucket index / omap)
    step(f"r{r} put 300 small", lambda: [s3.put_object(Bucket=b, Key=f"dir{k % 7}/obj{k}", Body=os.urandom(k * 13 % 4096)) for k in range(300)])
    def paged_list():
        n, tok = 0, None
        while True:
            kw = {"Bucket": b, "MaxKeys": 37}
            if tok:
                kw["ContinuationToken"] = tok
            resp = s3.list_objects_v2(**kw)
            n += resp.get("KeyCount", 0)
            if not resp.get("IsTruncated"):
                break
            tok = resp["NextContinuationToken"]
        assert n == 300, n
    step(f"r{r} paged list", paged_list)
    step(f"r{r} delimiter list", lambda: s3.list_objects_v2(Bucket=b, Delimiter="/"))
    # larger objects + ranged reads
    big = os.urandom(12 * 1024 * 1024 + 123)
    step(f"r{r} put 12M", lambda: s3.put_object(Bucket=b, Key="big", Body=big))
    def ranged():
        got = s3.get_object(Bucket=b, Key="big", Range="bytes=4194000-4194999")["Body"].read()
        assert got == big[4194000:4195000]
        assert s3.get_object(Bucket=b, Key="big")["Body"].read() == big
    step(f"r{r} ranged/full get", ranged)
    # multipart upload, including an aborted one
    def multipart():
        mp = s3.create_multipart_upload(Bucket=b, Key="mp")
        parts = []
        for pn in range(1, 4):
            data = os.urandom(5 * 1024 * 1024 + pn)
            e = s3.upload_part(Bucket=b, Key="mp", PartNumber=pn, UploadId=mp["UploadId"], Body=data)
            parts.append({"PartNumber": pn, "ETag": e["ETag"]})
        s3.list_parts(Bucket=b, Key="mp", UploadId=mp["UploadId"])
        s3.complete_multipart_upload(Bucket=b, Key="mp", UploadId=mp["UploadId"], MultipartUpload={"Parts": parts})
        ab = s3.create_multipart_upload(Bucket=b, Key="mp-abort")
        s3.upload_part(Bucket=b, Key="mp-abort", PartNumber=1, UploadId=ab["UploadId"], Body=os.urandom(5 * 1024 * 1024))
        s3.abort_multipart_upload(Bucket=b, Key="mp-abort", UploadId=ab["UploadId"])
    step(f"r{r} multipart", multipart)
    step(f"r{r} copy", lambda: s3.copy_object(Bucket=b, Key="big-copy", CopySource={"Bucket": b, "Key": "big"}))
    step(f"r{r} tagging", lambda: (s3.put_object_tagging(Bucket=b, Key="big", Tagging={"TagSet": [{"Key": "k", "Value": "v"}]}), s3.get_object_tagging(Bucket=b, Key="big")))
    # versioning
    def versioning():
        s3.put_bucket_versioning(Bucket=vb, VersioningConfiguration={"Status": "Enabled"})
        for v in range(5):
            s3.put_object(Bucket=vb, Key="v", Body=f"version {v}".encode())
        vers = s3.list_object_versions(Bucket=vb)["Versions"]
        assert len(vers) == 5, len(vers)
        s3.delete_object(Bucket=vb, Key="v")  # delete marker
        s3.get_object(Bucket=vb, Key="v", VersionId=vers[-1]["VersionId"])
    step(f"r{r} versioning", versioning)
    # bulk delete + cleanup
    def cleanup():
        for bucket in (b, vb):
            while True:
                resp = s3.list_object_versions(Bucket=bucket)
                objs = [{"Key": o["Key"], "VersionId": o["VersionId"]} for o in resp.get("Versions", []) + resp.get("DeleteMarkers", [])]
                if not objs:
                    break
                for i in range(0, len(objs), 1000):
                    s3.delete_objects(Bucket=bucket, Delete={"Objects": objs[i:i + 1000]})
            s3.delete_bucket(Bucket=bucket)
    step(f"r{r} bulk delete + delete buckets", cleanup)

print(f"S3 WORKLOAD DONE errors={errors}", flush=True)
