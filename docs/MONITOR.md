# Terminal dashboard

[繁體中文](../USAGE_GUIDE.md#即時儀表板)

## Try the demo

Run the public image in a terminal to view simulated temperatures and fan duty.

~~~bash
image=ghcr.io/df-wu/idrac-fan-control:latest
docker run --rm -it "$image" monitor --demo
~~~

| Key | Action |
| --- | --- |
| `d` | Toggle between idle and high workload in the demo. Temperature and duty change over several samples. |
| `f` | Toggle simulated sensor loss. The temperature trend shows a gap and the dashboard shows `Fail-safe`. |
| Space | Pause or resume the display. |
| `q` | Close the dashboard. |

## Open a live dashboard

After the controller writes its first cycle, run this from the installation directory. The first line selects the same local image as the running container.

~~~bash
image="$(docker inspect --format '{{.Image}}' idrac-fan-control)"
docker run --rm -it -v "$PWD/config:/config:ro" \
  -v "$PWD/logs:/var/log/fan-control:ro" "$image" monitor
~~~

For Compose, use the same project and service settings as the running controller. Select **Live dashboard** in `setup` when that container has the same log mount.

~~~bash
docker compose run --rm --no-deps idrac-fan-control monitor
~~~

Use `--once` for a single snapshot. Pass `--log` with the path inside the container when you use a different log directory or filename.

~~~bash
image="$(docker inspect --format '{{.Image}}' idrac-fan-control)"
docker run --rm -v "$PWD/logs:/var/log/fan-control:ro" \
  "$image" monitor --log /var/log/fan-control/fan_control.log --once
~~~

For interactive use, allow at least 38 columns and 17 rows. Pass `--ascii` to use ASCII graphs and `-e NO_COLOR=1` as a Docker option to disable color. [TrueNAS dashboard commands](TRUENAS.md#view-the-live-dashboard)

## Read the dashboard

Each point in a trend represents a recent completed cycle. Newer points appear on the right. **Decision temp** is the highest usable reading after source offsets. **Fan duty** is the percentage recorded by the controller. Use the iDRAC UI for actual fan RPM.

| Status | Meaning |
| --- | --- |
| `Normal` | The latest valid record came from a regular control cycle. |
| `Fail-safe` | The latest valid record shows the configured fail-safe duty. Check the controller logs for the unavailable temperature inputs. |
| `Stale` | The file modification time is older than the freshness threshold. The screen still shows the last recorded values. |
| `Waiting` | The dashboard has yet to find a complete, readable cycle record at the displayed path. |

The freshness threshold uses `HEALTHCHECK_MAX_AGE` in seconds. At `0` or when unset, it uses `CHECK_INTERVAL × 3 + COMMAND_TIMEOUT`. Exiting or pausing the dashboard affects only the display. [Troubleshooting](TROUBLESHOOTING.md)
