#!/bin/sh
# TestFlight notes for Xcode Cloud. Only Testflight/WhatToTest.en-CA.txt is edited by hand; en-US is generated.
set -e
# only an archive that goes to TestFlight has a signed app
[ -d "$CI_APP_STORE_SIGNED_APP_PATH" ] || exit 0
cd "$CI_PRIMARY_REPOSITORY_PATH"

branch="${CI_BRANCH:-${CI_TAG:-pull request $CI_PULL_REQUEST_NUMBER}}"
version=$(sed -n 's/^APP_DEV_VERSION *= *//p' Config.xcconfig | tr -d ' ')
commit=$(echo "$CI_COMMIT" | cut -c1-9)

# from the commit, so a second run doesn't append to its own output
text=$(git show HEAD:Testflight/WhatToTest.en-CA.txt 2>/dev/null || true)

# the clone may be shallow; missing history must not fail a finished build
git fetch --no-recurse-submodules --deepen 6 || true
commits=$(git log -6 --pretty=format:"%h %s" | nl -s ". " || true)

mkdir -p Testflight
{
    if [ -n "$text" ]; then printf '%s\n\n' "$text"; fi
    echo "$branch $version $commit" | tr -s ' '
    printf '\nLast commits:\n%s\n' "$commits"
} > Testflight/WhatToTest.en-US.txt
cp Testflight/WhatToTest.en-US.txt Testflight/WhatToTest.en-CA.txt
echo "TestFlight notes:"
cat Testflight/WhatToTest.en-US.txt
