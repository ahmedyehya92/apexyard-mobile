# iOS CI Pipeline — `ios-ci.yml`

> **Golden-path pipeline.** Copy the YAML below into `.github/workflows/ios-ci.yml` in your iOS project repo. Adjust the `env` block to match your scheme, project, and Xcode version.

## Configuration

| Variable | Default | Description |
|----------|---------|-------------|
| `SCHEME` | `MyApp` | Your Xcode scheme name |
| `PROJECT` | `MyApp.xcodeproj` | Your project or workspace file |
| `DESTINATION` | `platform=iOS Simulator,name=iPhone 16,OS=latest` | Test destination |
| `XCODE_VERSION` | `16.0` | Pin to your team's Xcode version |

### Signing secrets (NOT needed for CI — only for deploy pipelines)

- `APPLE_CERTIFICATE_BASE64` — base64-encoded `.p12` certificate
- `APPLE_CERTIFICATE_PASSWORD` — password for the `.p12`
- `PROVISIONING_PROFILE_BASE64` — base64-encoded `.mobileprovision`
- `KEYCHAIN_PASSWORD` — temporary password for the CI keychain

## Pipeline YAML

```yaml
# iOS CI Pipeline
# Copy this to .github/workflows/ios-ci.yml for iOS project CI.
#
# Agent: Rex (Code Quality) for iOS
# Trigger: every PR and every push to main
# Runner: macos-latest (required for Xcode and iOS Simulator)
# Purpose: build, test, lint, and coverage for Swift/iOS projects

name: iOS CI

on:
  pull_request:
    paths:
      - 'ios/**'
      - '**/*.swift'
      - '**/*.xcodeproj/**'
      - '**/*.xcworkspace/**'
      - 'Podfile'
      - 'Podfile.lock'
      - 'Package.swift'
      - 'Package.resolved'
  push:
    branches: [main]
    paths:
      - 'ios/**'
      - '**/*.swift'
      - '**/*.xcodeproj/**'
      - '**/*.xcworkspace/**'
      - 'Podfile'
      - 'Podfile.lock'
      - 'Package.swift'
      - 'Package.resolved'

permissions:
  contents: read
  pull-requests: write
  checks: write

concurrency:
  group: ${{ github.workflow }}-${{ github.ref }}
  cancel-in-progress: true

env:
  SCHEME: 'MyApp'
  PROJECT: 'MyApp.xcodeproj'
  DESTINATION: 'platform=iOS Simulator,name=iPhone 16,OS=latest'
  XCODE_VERSION: '16.0'

jobs:
  # =============================================
  # REX — iOS Code Quality
  # =============================================
  ios-quality:
    name: "🦖 Rex: iOS Code Quality"
    runs-on: macos-latest

    outputs:
      swiftlint: ${{ steps.swiftlint.outputs.status }}
      build: ${{ steps.build.outputs.status }}
      tests: ${{ steps.tests.outputs.status }}

    steps:
      - name: Checkout
        uses: actions/checkout@v4

      - name: Select Xcode Version
        run: |
          sudo xcode-select -s /Applications/Xcode_${{ env.XCODE_VERSION }}.app/Contents/Developer
          xcodebuild -version

      - name: Cache Swift Package Manager
        uses: actions/cache@v4
        with:
          path: |
            ~/Library/Developer/Xcode/DerivedData/**/SourcePackages
            .build
          key: ${{ runner.os }}-spm-${{ hashFiles('**/Package.resolved') }}
          restore-keys: |
            ${{ runner.os }}-spm-

      - name: Install CocoaPods Dependencies
        if: hashFiles('Podfile') != ''
        run: |
          gem install cocoapods
          pod install
        working-directory: ios

      - name: Resolve Swift Package Manager Dependencies
        if: hashFiles('Package.swift') != '' || hashFiles('ios/Package.swift') != ''
        run: xcodebuild -resolvePackageDependencies -project ${{ env.PROJECT }} -scheme ${{ env.SCHEME }}

      - name: SwiftLint
        id: swiftlint
        run: |
          if ! command -v swiftlint &> /dev/null; then
            brew install swiftlint
          fi
          if swiftlint lint --reporter json > swiftlint-report.json 2>&1; then
            echo "status=pass" >> $GITHUB_OUTPUT
          else
            VIOLATIONS=$(jq 'length' swiftlint-report.json 2>/dev/null || echo "unknown")
            echo "status=fail" >> $GITHUB_OUTPUT
            echo "::error::SwiftLint found $VIOLATIONS violations"
            exit 1
          fi

      - name: Build
        id: build
        run: |
          BUILD_CMD="xcodebuild build-for-testing"
          if ls *.xcworkspace 2>/dev/null || ls ios/*.xcworkspace 2>/dev/null; then
            BUILD_CMD="$BUILD_CMD -workspace ${{ env.PROJECT }}"
          else
            BUILD_CMD="$BUILD_CMD -project ${{ env.PROJECT }}"
          fi
          BUILD_CMD="$BUILD_CMD -scheme ${{ env.SCHEME }}"
          BUILD_CMD="$BUILD_CMD -destination '${{ env.DESTINATION }}'"
          BUILD_CMD="$BUILD_CMD -quiet CODE_SIGNING_ALLOWED=NO"

          if eval $BUILD_CMD; then
            echo "status=pass" >> $GITHUB_OUTPUT
          else
            echo "status=fail" >> $GITHUB_OUTPUT
            exit 1
          fi

      - name: Run Tests
        id: tests
        run: |
          TEST_CMD="xcodebuild test-without-building"
          if ls *.xcworkspace 2>/dev/null || ls ios/*.xcworkspace 2>/dev/null; then
            TEST_CMD="$TEST_CMD -workspace ${{ env.PROJECT }}"
          else
            TEST_CMD="$TEST_CMD -project ${{ env.PROJECT }}"
          fi
          TEST_CMD="$TEST_CMD -scheme ${{ env.SCHEME }}"
          TEST_CMD="$TEST_CMD -destination '${{ env.DESTINATION }}'"
          TEST_CMD="$TEST_CMD -enableCodeCoverage YES -quiet CODE_SIGNING_ALLOWED=NO"

          if eval $TEST_CMD; then
            echo "status=pass" >> $GITHUB_OUTPUT
          else
            echo "status=fail" >> $GITHUB_OUTPUT
            exit 1
          fi

      - name: Generate Coverage Report
        if: steps.tests.outputs.status == 'pass'
        run: |
          xcrun xccov view --report ~/Library/Developer/Xcode/DerivedData/*/Logs/Test/*.xcresult > coverage.txt 2>/dev/null || true
          COVERAGE=$(grep -oE '[0-9]+\.[0-9]+%' coverage.txt | head -1 || echo "N/A")
          echo "## iOS Code Coverage: $COVERAGE" >> $GITHUB_STEP_SUMMARY

      - name: Upload Test Results
        if: always()
        uses: actions/upload-artifact@v4
        with:
          name: ios-test-results
          path: |
            swiftlint-report.json
            coverage.txt
          retention-days: 14

  # =============================================
  # SHIELD — iOS Security
  # =============================================
  ios-security:
    name: "🛡️ Shield: iOS Security"
    runs-on: macos-latest
    needs: ios-quality

    outputs:
      sast: ${{ steps.sast.outputs.status }}
      secrets: ${{ steps.secrets.outputs.status }}

    steps:
      - name: Checkout
        uses: actions/checkout@v4
        with:
          fetch-depth: 0

      - name: Semgrep SAST (Swift)
        id: sast
        uses: returntocorp/semgrep-action@v1
        with:
          config: >-
            p/security-audit
            p/owasp-top-ten
            p/swift
        continue-on-error: true

      - name: Secrets Detection
        id: secrets
        uses: trufflesecurity/trufflehog@main
        with:
          path: ./
          base: ${{ github.event.repository.default_branch }}
          head: HEAD
          extra_args: --only-verified
        continue-on-error: true

      - name: Check for Hardcoded Secrets in Plist
        run: |
          FOUND=0
          for f in $(find . -name '*.plist' -not -path './.git/*' -not -path '*Pods*'); do
            if grep -qE '(api_key|secret|password|token)\s*=' "$f" 2>/dev/null; then
              echo "::warning file=$f::Potential hardcoded secret in plist file"
              FOUND=1
            fi
          done
          if [ "$FOUND" -eq 1 ]; then
            echo "::warning::Potential secrets found in plist files — review manually"
          fi

  # =============================================
  # CI Summary
  # =============================================
  summary:
    name: "📊 iOS CI Summary"
    runs-on: ubuntu-latest
    needs: [ios-quality, ios-security]
    if: always()

    steps:
      - name: Generate Summary
        run: |
          cat << EOF >> $GITHUB_STEP_SUMMARY
          # 🤖 iOS CI Pipeline Summary

          ## Code Quality (Rex)

          | Check | Status |
          |-------|--------|
          | SwiftLint | ${{ needs.ios-quality.outputs.swiftlint == 'pass' && '✅ Pass' || '❌ Fail' }} |
          | Build | ${{ needs.ios-quality.outputs.build == 'pass' && '✅ Pass' || '❌ Fail' }} |
          | Tests | ${{ needs.ios-quality.outputs.tests == 'pass' && '✅ Pass' || '❌ Fail' }} |

          ## Security (Shield)

          | Check | Status |
          |-------|--------|
          | SAST (Semgrep) | ${{ needs.ios-security.outputs.sast != 'fail' && '✅ Pass' || '⚠️ Issues' }} |
          | Secrets Detection | ${{ needs.ios-security.outputs.secrets != 'fail' && '✅ Pass' || '⚠️ Issues' }} |

          ---
          *iOS pipeline powered by Rex and Shield agents.*
          EOF

      - name: Check overall status
        if: needs.ios-quality.result == 'failure' || needs.ios-security.result == 'failure'
        run: exit 1
```
