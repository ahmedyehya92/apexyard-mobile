# {Short Title}

> In the context of {context}, facing {concern}, I decided to submit {app name} v{version} ({build number}) to {platform(s)} to achieve {goal}, accepting {tradeoff}.

**Release version**: {semver, e.g. 2.4.0}
**Build number**: {incrementing integer, e.g. 142}
**Platform(s)**: ios | android | both
**Distribution track**: TestFlight / Play Internal / Play Alpha / Play Beta / App Store / Play Production
**Phased rollout**: yes / no — {percentage and timeline if yes}

## Context

{Why this release is being submitted now. What features, fixes, or compliance requirements drove the timing. Non-obvious context only — don't re-derive what's already in the ticket.}

## Options Considered

| Option | Pros | Cons |
|--------|------|------|
| {option 1 — e.g. "Full rollout immediately"} | {pros} | {cons} |
| {option 2 — e.g. "Phased rollout 1% → 10% → 50% → 100%"} | {pros} | {cons} |
| {option 3 — e.g. "Staged by region"} | {pros} | {cons} |

## Decision

Chosen: **{option}**, because {justification}.

## Rollback Plan

**Critical constraint: native app releases are IRREVERSIBLE.** Once published, you cannot un-publish or revert to a previous binary on the App Store or Google Play. The rollback strategies below are mitigations, not true rollbacks.

1. **Phased rollout halt** — if phased rollout is enabled, stop the rollout at the current percentage to prevent further exposure
2. **Server-side kill switch** — {describe the feature flag or API response that disables the problematic feature client-side}
3. **Force-update mechanism** — {describe how to trigger a mandatory update to a new binary that fixes the issue, e.g. minimum version enforcement}
4. **Expedited review** — {iOS: request expedited App Store review for a hotfix; Android: rollout a new release with higher version code}
5. **Previous build reactivation** — {Android only: unpublish the current release and re-promote the previous build from the Play Console}

**Rollback tested against**: {describe how the kill switch or force-update was validated}
**Rollback trigger criteria**: {specific thresholds that activate rollback, e.g. "crash-free rate drops below 99% for 1 hour"}

## Phased Rollout

If phased rollout is enabled:

| Phase | Percentage | Duration | Go/No-Go Criteria |
|-------|-----------|----------|-------------------|
| Phase 1 | {e.g. 1%} | {e.g. 24 hours} | Crash-free rate > 99.5%, no P0/P1 bugs |
| Phase 2 | {e.g. 10%} | {e.g. 24 hours} | Crash-free rate > 99.5%, ANR rate < 0.5% |
| Phase 3 | {e.g. 50%} | {e.g. 24 hours} | Crash-free rate > 99.5%, no new 1-star reviews |
| Phase 4 | {e.g. 100%} | N/A — full rollout | All prior criteria sustained |

## Pre-Submission Checklist

- [ ] **Screenshots**: Updated for all required device sizes (iPhone 6.7", 6.5", 5.5"; Android phone, 7" tablet, 10" tablet)
- [ ] **App description**: Updated with new features, reviewed for accuracy
- [ ] **Release notes / What's New**: Written in user-friendly language, localized for all supported languages
- [ ] **Privacy nutrition labels**: Updated if any data collection changed (iOS: App Privacy details; Android: Data safety section)
- [ ] **Age rating**: Confirmed still accurate after changes (iOS: Age Rating; Android: Content rating)
- [ ] **ATT / consent flows**: If tracking or data collection changed, confirm consent dialogs are correct
- [ ] **Permissions**: No new runtime permissions added without justification in description
- [ ] **Deep links / URL schemes**: Tested and registered correctly in store listing
- [ ] **App size**: Within acceptable range (note current size: {size})
- [ ] **Minimum OS version**: Not changed without explicit approval (current: {iOS X.X / Android API N})

## TestFlight / Internal Track Validation

- [ ] **TestFlight review passed** (iOS) / **Internal test track passed** (Android)
- [ ] **External test group** (if applicable) validated for at least {N} hours
- [ ] **Smoke tests** pass on: {list device/OS combinations tested}
- [ ] **No regression** in critical flows: {list top 3-5 user flows}
- [ ] **Performance baseline**: cold start < {N}s, crash-free rate > {N}%

## Monitoring Plan

What to watch after submission and during rollout:

- **Crash-free session rate**: target > 99.5% (source: {Crashlytics / Sentry})
- **ANR rate**: target < 0.5% (Android, source: {Play Console Vitals / Crashlytics})
- **Cold start time**: target < {N}s (source: {Firebase Performance / custom trace})
- **App store rating**: watch for new 1-2 star reviews referencing this release
- **User feedback**: monitor {support channel / review responses} for {first 72 hours}
- **Feature-specific metrics**: {any new feature that needs validation}

**Alert thresholds**:
- Crash-free rate < 99% for 1 hour → halt rollout, begin rollback procedure
- ANR rate > 1% for 1 hour → halt rollout
- More than 5 new 1-star reviews referencing a crash or data loss → halt rollout

## Go/No-Go Criteria

Before proceeding to full rollout:

- [ ] Crash-free session rate > 99.5% sustained for {N} hours at current phase
- [ ] ANR rate < 0.5% sustained for {N} hours
- [ ] No P0 or P1 bugs reported in current phase
- [ ] App store rating has not dropped below {N} stars
- [ ] All monitoring dashboards are green
- [ ] On-call SRE has confirmed readiness

## Consequences

- {consequence 1 — e.g. "Users on iOS {version} will receive the new checkout flow"}
- {consequence 2 — e.g. "Android users below API {N} can no longer update (min OS bump)"}
- {consequence 3 — e.g. "Phased rollout means up to {N} days before all users see the update"}

## Artifacts

- Ticket: {#N in tracker repo}
- Release build: {link to CI job or TestFlight build}
- Commits / PRs included: {list or range}
- TestFlight / internal track validation evidence: {screenshots / CI link}
- Post-rollout dashboard snapshot: {link once rollout reaches 100%}
