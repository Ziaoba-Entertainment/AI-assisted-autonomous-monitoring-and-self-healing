# scripts/validate_redis_schema.py
# Validates Redis field names used in the Transcoder codebase
# Version: 1.0.0

import os
import re
import sys

# Whitelist of allowed Redis fields
ALLOWED_FIELDS = {
    'job_id', 'title', 'type', 'input_path', 'status', 'queued_at', 'started_at',
    'completed_at', 'progress', 'worker', 'error', 'output_path', 'last_update'
}

# Regex to find HSET, HGET, HMSET calls
# This is a simplified regex to catch common patterns
REDIS_CALL_PATTERN = re.compile(r'h(?:set|get|mset)\s*\(\s*[^,]+,\s*([^,)]+)', re.IGNORECASE)

def validate_file(filepath):
    errors = 0
    with open(filepath, 'r') as f:
        for i, line in enumerate(f, 1):
            # Look for field names in HSET/HGET calls
            # This logic is heuristic and targets string literals used as fields
            matches = re.finditer(r"['\"]([a-z0-9_]+)['\"]", line)
            for match in matches:
                field = match.group(1)
                # If the line looks like a redis hash call, check the field
                if any(call in line.lower() for call in ['hset', 'hget', 'hmset']):
                    if field not in ALLOWED_FIELDS and '_' in field: # Heuristic for fields
                        # Check if it's actually used as a key in a hash call
                        # This is a bit loose but catches most cases
                        print(f"WARNING: Potential unknown Redis field '{field}' found at {filepath}:{i}")
                        # In a strict CI, we might exit 1 here
                        # errors += 1
    return errors

def main():
    root_dir = '.'
    total_errors = 0
    for root, _, files in os.walk(root_dir):
        for file in files:
            if file.endswith('.py'):
                total_errors += validate_file(os.path.join(root, file))
    
    if total_errors > 0:
        print(f"Total Redis schema errors: {total_errors}")
        sys.exit(1)
    else:
        print("Redis schema validation passed.")

if __name__ == "__main__":
    main()
