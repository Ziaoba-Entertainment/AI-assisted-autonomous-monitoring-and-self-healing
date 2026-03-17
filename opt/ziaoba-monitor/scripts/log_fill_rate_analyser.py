#!/usr/bin/env python3
# /opt/ziaoba-monitor/scripts/log_fill_rate_analyser.py
# Standalone Log Analyser for Ziaoba Ad Fill Rate
# Version: 1.0.0

import os
import re
import time
import collections
from pathlib import Path

# Config
LOG_PATH = Path('/opt/adserver/adserver.log')
OUTPUT_PATH = Path('/tmp/ziaoba_fill_rate.txt')
WINDOW_SECONDS = 3600
UPDATE_INTERVAL = 60
LOG_INTERVAL = 300

# Regex for fill rate
# Pattern: 'Stitched (?P<content_type>\S+)/(?P<title>\S+): pre=(?P<pre>\d+), mid=(?P<mid>\d+), post=(?P<post>\d+)'
PATTERN = re.compile(r'Stitched \S+/\S+: pre=(\d+), mid=(\d+), post=(\d+)')

def follow(file_path):
    """Generator that yields new lines from a file, handling rotation."""
    try:
        file = open(file_path, 'r')
        file.seek(0, os.SEEK_END)
        last_inode = os.fstat(file.fileno()).st_ino
        
        while True:
            line = file.readline()
            if not line:
                # Check for rotation
                try:
                    if os.path.exists(file_path):
                        current_inode = os.stat(file_path).st_ino
                        if current_inode != last_inode:
                            file.close()
                            file = open(file_path, 'r')
                            last_inode = current_inode
                            print(f"Log rotated, re-opened {file_path}")
                            continue
                except Exception:
                    pass
                time.sleep(0.1)
                continue
            yield line
    except (FileNotFoundError, PermissionError) as e:
        print(f"Error opening log file: {e}")
        return

def main():
    print(f"Starting log analyser on {LOG_PATH}")
    # Deque of (timestamp, has_ads)
    history = collections.deque()
    
    last_update = time.time()
    last_log = time.time()
    
    for line in follow(LOG_PATH):
        match = PATTERN.search(line)
        if match:
            pre, mid, post = map(int, match.groups())
            has_ads = not (pre == 0 and mid == 0 and post == 0)
            history.append((time.time(), has_ads))
        
        now = time.time()
        
        # Clean up old entries
        while history and history[0][0] < now - WINDOW_SECONDS:
            history.popleft()
            
        # Periodic update of output file
        if now - last_update >= UPDATE_INTERVAL:
            if history:
                fill_rate = sum(1 for _, has_ads in history if has_ads) / len(history) * 100
            else:
                fill_rate = 100.0 # Default to 100 if no data
                
            try:
                with open(OUTPUT_PATH, 'w') as f:
                    f.write(f"{fill_rate:.2f}")
            except Exception as e:
                print(f"Error writing fill rate: {e}")
                
            last_update = now
            
        # Periodic logging
        if now - last_log >= LOG_INTERVAL:
            if history:
                fill_rate = sum(1 for _, has_ads in history if has_ads) / len(history) * 100
                print(f"FillRate: {fill_rate:.1f}% over last {len(history)} requests")
            else:
                print("FillRate: No data in window")
            last_log = now

if __name__ == "__main__":
    main()
