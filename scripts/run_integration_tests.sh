#!/usr/bin/env bash
# Runs every integration test file, even after a failure, and exits non-zero
# if any file failed. (android-emulator-runner runs each line of its `script:`
# separately, so the loop lives here.)
set -u

failed=()
for test_file in integration_test/*_test.dart; do
  echo "Running $test_file..."
  if flutter drive --driver=test_driver/integration_test.dart \
    --target="$test_file" -d emulator-5554 --dart-define-from-file=env.json; then
    echo "PASSED: $test_file"
  else
    echo "FAILED: $test_file"
    failed+=("$test_file")
  fi
done

if [ "${#failed[@]}" -gt 0 ]; then
  echo "Failed integration test files:"
  printf '  %s\n' "${failed[@]}"
  exit 1
fi
