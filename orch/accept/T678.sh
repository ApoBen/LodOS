#!/bin/bash
grep -q '^RESULT: BAZAAR_WINDOW=1' orch/tasks/T678.md && test -s docs/screens/T678-bazaar.png
