# Contributing

Describe the behavior you changed and how you verified it. Use the container fixtures for IPMI, SMART, SSH, and GPU testing. Include model, firmware, and results when reporting a hardware test. Keep live settings, credentials, and logs out of Git and public review output.

## Checks

Run these commands in a checkout with Docker, Docker Compose, Bash, Make, and Python 3.

~~~bash
make test-container
make test-docs
git diff --check
~~~

The container tests cover the packaged setup wizard, sensor loss, IPMI write recovery, monitoring, and TrueNAS deployment and shutdown. GitHub Actions also checks the Compose recipes. Eligible pull requests in this repository publish a verified `pr-<number>` preview after testing. [Release checklist](docs/RELEASING.md)

## Documentation

Keep the English and Traditional Chinese README commands, defaults, and compatibility notes in sync. The operations and troubleshooting guides use Traditional Chinese.

## CodeRabbit reviews

The GitHub App configuration requests incremental reviews on ready pull requests into the default branch, `master`. It enables automatic review decisions for eligible pull requests. The App needs access to this repository to review it. [Repository configuration](.coderabbit.yaml) · [Automatic review settings](https://docs.coderabbit.ai/pr-reviews/when-reviews-run)

Install the CodeRabbit GitHub App for this repository, enable reviews in the CodeRabbit dashboard, and verify the check on a ready pull request. If review is skipped, check the App's repository access, the target branch and the reason reported by the check. [GitHub App](https://github.com/apps/coderabbitai) · [CodeRabbit dashboard](https://app.coderabbit.ai/) · [Plan eligibility](https://docs.coderabbit.ai/management/plans)

Use `@coderabbitai review` to request another review. Validate configuration changes against the official schema. [Configuration schema](https://coderabbit.ai/integrations/schema.v2.json)
