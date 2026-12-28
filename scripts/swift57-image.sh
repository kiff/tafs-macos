#!/bin/sh
# Swift 5.7's image for the jobs that need no Mac, by its one digest, from the first of three public mirrors that
# answers, and its name printed. Each mirror has its own limit for pulls with nobody signed in (on 27 Dec ECR's
# answered "Data limit exceeded", twice); the digest makes it the same bytes whichever answers.
set -u
DIGEST=sha256:102e52a55a1c2c8ee6d4520d65a9662a2c5ad45b774b14beb281676b022d3b2a
for mirror in public.ecr.aws/docker/library/swift mirror.gcr.io/library/swift docker.io/library/swift; do
    for try in 1 2; do
        if docker pull -q "$mirror@$DIGEST" > /dev/null; then
            echo "$mirror@$DIGEST"
            exit 0
        fi
        sleep 10
    done
    echo "$mirror didn't give Swift 5.7's image" >&2
done
exit 1
