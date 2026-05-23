# Android CI Pipeline — `android-ci.yml`

> **Golden-path pipeline.** Copy the YAML below into `.github/workflows/android-ci.yml` in your Android project repo. Adjust the `env` block to match your module and JDK version.

## Pipeline YAML

```yaml
name: Android CI

on:
  pull_request:
    paths:
      - 'android/**'
      - '**/*.kt'
      - '**/*.java'
      - '**/*.gradle'
      - '**/*.gradle.kts'
      - 'gradle/**'
      - 'build.gradle'
      - 'build.gradle.kts'
      - 'settings.gradle'
      - 'settings.gradle.kts'
      - 'gradle.properties'
  push:
    branches: [main]

permissions:
  contents: read
  pull-requests: write
  checks: write

concurrency:
  group: ${{ github.workflow }}-${{ github.ref }}
  cancel-in-progress: true

env:
  JAVA_VERSION: '17'
  JAVA_DISTRIBUTION: 'temurin'
  MODULE: 'app'  # Replace with your main module name

jobs:
  # =============================================
  # REX — Android Code Quality
  # =============================================
  android-quality:
    name: "🦖 Rex: Android Code Quality"
    runs-on: ubuntu-latest

    outputs:
      ktlint: ${{ steps.ktlint.outputs.status }}
      detekt: ${{ steps.detekt.outputs.status }}
      build: ${{ steps.build.outputs.status }}
      tests: ${{ steps.tests.outputs.status }}

    steps:
      - name: Checkout
        uses: actions/checkout@v4

      - name: Setup JDK
        uses: actions/setup-java@v4
        with:
          java-version: ${{ env.JAVA_VERSION }}
          distribution: ${{ env.JAVA_DISTRIBUTION }}

      - name: Cache Gradle
        uses: actions/cache@v4
        with:
          path: |
            ~/.gradle/caches
            ~/.gradle/wrapper
          key: ${{ runner.os }}-gradle-${{ hashFiles('**/*.gradle*', '**/gradle-wrapper.properties') }}
          restore-keys: |
            ${{ runner.os }}-gradle-

      - name: Grant Gradle Wrapper Execute Permission
        run: chmod +x gradlew

      - name: ktlint
        id: ktlint
        run: |
          if ./gradlew ktlintCheck; then
            echo "status=pass" >> $GITHUB_OUTPUT
          else
            echo "status=fail" >> $GITHUB_OUTPUT
            echo "::error::ktlint found formatting violations"
            exit 1
          fi

      - name: Detekt
        id: detekt
        run: |
          if ./gradlew detekt; then
            echo "status=pass" >> $GITHUB_OUTPUT
          else
            echo "status=fail" >> $GITHUB_OUTPUT
            echo "::error::Detekt found static analysis violations"
            exit 1
          fi

      - name: Build
        id: build
        run: |
          if ./gradlew assembleDebug; then
            echo "status=pass" >> $GITHUB_OUTPUT
          else
            echo "status=fail" >> $GITHUB_OUTPUT
            exit 1
          fi

      - name: Run Tests
        id: tests
        run: |
          if ./gradlew testDebugUnitTest; then
            echo "status=pass" >> $GITHUB_OUTPUT
          else
            echo "status=fail" >> $GITHUB_OUTPUT
            exit 1
          fi

      - name: Generate JaCoCo Coverage Report
        if: steps.tests.outputs.status == 'pass'
        run: |
          ./gradlew jacocoTestReport || true
          COVERAGE=$(grep -oP '(?<=<counter type="LINE" missed=")\d+' \
            "${{ env.MODULE }}/build/reports/jacoco/test/html/index.html" 2>/dev/null || echo "N/A")
          echo "## Android Unit Test Coverage" >> $GITHUB_STEP_SUMMARY
          echo "See report in artifacts." >> $GITHUB_STEP_SUMMARY

      - name: Upload Artifacts
        if: always()
        uses: actions/upload-artifact@v4
        with:
          name: android-artifacts
          path: |
            ${{ env.MODULE }}/build/outputs/apk/debug/*.apk
            ${{ env.MODULE }}/build/reports/
            build/reports/
          retention-days: 14

  # =============================================
  # SHIELD — Android Security
  # =============================================
  android-security:
    name: "🛡️ Shield: Android Security"
    runs-on: ubuntu-latest
    needs: android-quality

    outputs:
      sast: ${{ steps.sast.outputs.status }}
      secrets: ${{ steps.secrets.outputs.status }}

    steps:
      - name: Checkout
        uses: actions/checkout@v4
        with:
          fetch-depth: 0

      - name: Semgrep SAST (Kotlin/Java)
        id: sast
        uses: returntocorp/semgrep-action@v1
        with:
          config: >-
            p/security-audit
            p/owasp-top-ten
            p/java
            p/kotlin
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

      - name: Check for Hardcoded Secrets in Gradle/BuildConfig
        run: |
          FOUND=0
          for f in $(find . -name 'build.gradle*' -not -path './.git/*'); do
            if grep -qiE '(api_key|secret|password|token)\s*=\s*"' "$f" 2>/dev/null; then
              echo "::warning file=$f::Potential hardcoded secret in Gradle build file"
              FOUND=1
            fi
          done
          for f in $(find . -name 'gradle.properties' -not -path './.git/*'); do
            if grep -qiE '(signing|keystore|password).*=.*[A-Za-z0-9]{8,}' "$f" 2>/dev/null; then
              echo "::warning file=$f::Potential signing secret in gradle.properties"
              FOUND=1
            fi
          done
          if [ "$FOUND" -eq 1 ]; then
            echo "::warning::Potential secrets found in build files — review manually"
          fi

  # =============================================
  # CI Summary
  # =============================================
  summary:
    name: "📊 Android CI Summary"
    runs-on: ubuntu-latest
    needs: [android-quality, android-security]
    if: always()

    steps:
      - name: Generate Summary
        run: |
          cat << EOF >> $GITHUB_STEP_SUMMARY
          # 🤖 Android CI Pipeline Summary

          ## Code Quality (Rex)

          | Check | Status |
          |-------|--------|
          | ktlint | ${{ needs.android-quality.outputs.ktlint == 'pass' && '✅ Pass' || '❌ Fail' }} |
          | Detekt | ${{ needs.android-quality.outputs.detekt == 'pass' && '✅ Pass' || '❌ Fail' }} |
          | Build | ${{ needs.android-quality.outputs.build == 'pass' && '✅ Pass' || '❌ Fail' }} |
          | Tests | ${{ needs.android-quality.outputs.tests == 'pass' && '✅ Pass' || '❌ Fail' }} |

          ## Security (Shield)

          | Check | Status |
          |-------|--------|
          | SAST (Semgrep) | ${{ needs.android-security.outputs.sast != 'fail' && '✅ Pass' || '⚠️ Issues' }} |
          | Secrets Detection | ${{ needs.android-security.outputs.secrets != 'fail' && '✅ Pass' || '⚠️ Issues' }} |

          ---
          *Android pipeline powered by Rex and Shield agents.*
          EOF

      - name: Check overall status
        if: needs.android-quality.result == 'failure' || needs.android-security.result == 'failure'
        run: exit 1
```
