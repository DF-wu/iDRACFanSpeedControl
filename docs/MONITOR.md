# Terminal dashboard

[繁體中文](../USAGE_GUIDE.md#即時儀表板)

## Try the demo

Run `make monitor-demo` from the project directory in a terminal. On a Linux host without Make, run `bash src/fan-control-monitor.sh --demo`. The demo uses simulated readings.

| Key | Action |
| --- | --- |
| `d` | Toggle between idle and high workload in the demo. Temperature and duty change over several samples. |
| `f` | Toggle simulated sensor loss. The temperature trend shows a gap and the dashboard shows `Fail-safe`. |
| Space | Pause or resume the display. |
| `q` | Close the dashboard. |

## Open a live dashboard

Once the controller writes its first cycle, run `make monitor` from the Compose checkout or choose **Live dashboard** in `make tui`. Both read the host's `logs/fan_control.log` by default and read `LOG_FILE` from `.env` if you changed the filename.

With a Compose image that includes `monitor`, use the same Compose settings as the running controller.

~~~bash
docker compose run --rm --no-deps idrac-fan-control monitor
~~~

To use a build from your checkout while the published image is on an older version, build it locally and set the image for that one command.

~~~bash
make docker-build
IDRAC_FAN_CONTROL_IMAGE=idrac-fan-control:local \
  docker compose run --rm --no-deps idrac-fan-control monitor
~~~

If you store logs elsewhere, pass the host path with `--log`. For scripts or piped output, `--once` prints a single snapshot. Output without a terminal falls back to a snapshot automatically.

~~~bash
bash src/fan-control-monitor.sh --log /path/to/fan_control.log --once
~~~

For interactive use, allow at least 38 columns and 17 rows. Set `NO_COLOR=1` to disable color. If chart characters render poorly, open the dashboard with ASCII graphs.

~~~bash
bash src/fan-control-tui.sh --monitor --ascii
~~~

[TrueNAS dashboard commands](TRUENAS.md#view-the-live-dashboard)

## Read the dashboard

Each point in a trend represents a recent completed cycle. Newer points appear on the right. **Decision temp** is the highest usable reading after source offsets. **Fan duty** is the percentage recorded by the controller. Use the iDRAC UI for actual fan RPM.

| Status | Meaning |
| --- | --- |
| `Normal` | The latest valid record came from a regular control cycle. |
| `Fail-safe` | The latest valid record shows the configured fail-safe duty. Check the controller logs for the unavailable temperature inputs. |
| `Stale` | The file modification time is older than the freshness threshold. The screen still shows the last recorded values. |
| `Waiting` | The dashboard has yet to find a complete, readable cycle record at the displayed path. |

The freshness threshold uses `HEALTHCHECK_MAX_AGE` in seconds. At `0` or when unset, it uses `CHECK_INTERVAL × 3 + COMMAND_TIMEOUT`. Exiting or pausing the dashboard affects only the display. [Troubleshooting](TROUBLESHOOTING.md)
