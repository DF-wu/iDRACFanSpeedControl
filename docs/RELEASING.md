# Release checklist

GitHub releases currently end at `v2.0.1`. The changelog tracks `v3.0.0` under Unreleased. [Changelog](../CHANGELOG.md) · [Published releases](https://github.com/DF-wu/iDRACFanSpeedControl/releases)

## Prepare the release

1. Review the changelog against the changes since the previous release. Record the hardware and firmware actually verified, and include the migration steps and the known-good rollback image.
2. Finalize the changelog with the release version and date and merge those changes. Select a reviewed commit from `origin/master` with successful container tests, documentation checks, and image publication. Record its full commit SHA and CI results. Use `make test-container` and `make test-docs` to reproduce the checks locally.
3. Confirm the tag lookup succeeds with empty output and the printed SHA matches the reviewed commit. Run the publish commands in the same shell.

~~~bash
git fetch origin master --tags &&
release_commit="$(git rev-parse origin/master)" &&
printf '%s\n' "$release_commit" &&
git ls-remote --tags origin refs/tags/v3.0.0
~~~

## Publish

Push the annotated tag when ready to publish. The tag push starts the image workflow.

~~~bash
test -n "$release_commit" &&
git tag -a v3.0.0 "$release_commit" -m "Release v3.0.0" &&
git push origin refs/tags/v3.0.0
~~~

Wait for the test and publish jobs. The workflow verifies the tested image before pushing and pulls each published tag anonymously. For `v3.0.0` the tags are `3.0.0`, `3.0`, and `sha-<short-sha>`. `latest` follows `master` pushes. Eligible PRs in this repository publish `pr-<number>` previews. [Publication workflow](../.github/workflows/docker-publish.yml)

Record the versioned image digest, then publish the GitHub release with the reviewed changelog and migration notes saved to `release-notes-v3.0.0.md`.

~~~bash
docker buildx imagetools inspect ghcr.io/df-wu/idrac-fan-control:3.0.0
gh release create v3.0.0 --repo DF-wu/iDRACFanSpeedControl \
  --verify-tag --title v3.0.0 --notes-file release-notes-v3.0.0.md
~~~

## Rollback

Stop the controller and confirm that the original iDRAC has resumed Dell automatic fan control. Reapply the saved configuration and known-good image digest. Use `validate` and `diagnose` for rollback images that support those commands. For v2.0.1, check iDRAC read access through its web UI and use the saved legacy deployment procedure to restart under supervision. The v2.0.1 entrypoint uses `OPERATION_MODE` regardless of CLI arguments and can apply fan settings as soon as the container starts. [Upgrade and rollback](../USAGE_GUIDE.md#升級與回復)
