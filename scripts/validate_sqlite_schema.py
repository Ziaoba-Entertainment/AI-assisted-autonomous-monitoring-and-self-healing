# scripts/validate_sqlite_schema.py
# Validates SQLite column names used in the Ad Server codebase
# Version: 1.0.0

import os
import re
import sys

VALID_COLUMNS = {
    'ads': {
        'id', 'folder_name', 'priority', 'active', 'play_count',
        'max_plays', 'placement_pre', 'placement_mid', 'placement_post'
    },
    'impressions': {
        'id', 'ad_id', 'content_path', 'placement', 'session_id', 'played_at'
    }
}

def validate_file(filepath):
    errors = 0
    with open(filepath, 'r') as f:
        content = f.read()
        
        # Check 'ads' table queries
        ads_matches = re.findall(r"SELECT\s+(.*?)\s+FROM\s+ads", content, re.IGNORECASE | re.DOTALL)
        for match in ads_matches:
            cols = [c.strip() for c in match.split(',')]
            for col in cols:
                if col == '*': continue
                clean_col = col.split('.')[-1].strip()
                if clean_col not in VALID_COLUMNS['ads']:
                    print(f"ERROR: Invalid column '{clean_col}' for table 'ads' in {filepath}")
                    errors += 1
                    
        # Check 'impressions' table queries
        imp_matches = re.findall(r"INSERT\s+INTO\s+impressions\s*\((.*?)\)", content, re.IGNORECASE | re.DOTALL)
        for match in imp_matches:
            cols = [c.strip() for c in match.split(',')]
            for col in cols:
                if col not in VALID_COLUMNS['impressions']:
                    print(f"ERROR: Invalid column '{col}' for table 'impressions' in {filepath}")
                    errors += 1
                    
    return errors

def main():
    total_errors = 0
    for root, _, files in os.walk('.'):
        for file in files:
            if file.endswith('.py'):
                total_errors += validate_file(os.path.join(root, file))
                
    if total_errors > 0:
        sys.exit(1)
    else:
        print("SQLite schema validation passed.")

if __name__ == "__main__":
    main()
