#!/bin/bash
# scripts/validate_hls_config.sh
# Validates HLS configuration in the Transcoder codebase
# Version: 1.0.0

set -euo pipefail

echo "Starting HLS Configuration Validation..."

# 1. All HLS output paths contain /srv/vod/hls/{movies|tv}/
echo "Checking HLS output paths..."
if grep -r "/srv/vod/hls/" . | grep -vE "/srv/vod/hls/(movies|tv)/" | grep ".py"; then
    echo "ERROR: Found HLS output paths not matching /srv/vod/hls/{movies|tv}/"
    exit 1
fi

# 2. All 4 rendition names (1080p, 720p, 480p, 360p) are referenced
echo "Checking rendition references..."
for res in "1080p" "720p" "480p" "360p"; do
    if ! grep -rq "$res" .; then
        echo "ERROR: Rendition $res is not referenced in the codebase."
        exit 1
    fi
done

# 3. Segment pattern stream_%v_%03d.ts is used
echo "Checking segment patterns..."
if ! grep -rq "stream_%v_%03d.ts" .; then
    echo "ERROR: Segment pattern 'stream_%v_%03d.ts' not found."
    exit 1
fi

# 4. No hardcoded Redis passwords appear in Python files
echo "Checking for hardcoded Redis passwords..."
# Look for common patterns like password='...' or password="..."
if grep -rE "password\s*=\s*['\"][^'\"]+['\"]" . --include="*.py" | grep -v "os.getenv" | grep -v "environ.get"; then
    echo "ERROR: Potential hardcoded Redis password found in Python files."
    exit 1
fi

echo "HLS Configuration Validation Passed Successfully."
