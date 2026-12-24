# vpa-stats

Weekly activity charts for the [Vertical Pod Autoscaler](https://github.com/kubernetes/autoscaler/tree/master/vertical-pod-autoscaler):
issues and pull requests in `kubernetes/autoscaler` labeled `area/vertical-pod-autoscaler`.

The latest charts are posted in [issue #1](../../issues/1).

## Charts

| File | Shows |
|---|---|
| `vpa-monthly-activity.svg` | Issues and pull requests opened per month |
| `vpa-backlog.svg` | Open issues and pull requests at the end of each month |
| `vpa-monthly-closed.svg` | Issues closed, pull requests merged, and pull requests closed without merging per month |
| `vpa-time-to-merge.svg` | Median and 90th-percentile days from opening to merge, by merge month |
| `vpa-monthly-bots.svg` | Items opened by Dependabot, Renovate and k8s-infra-cherrypick-robot |

All charts except `vpa-monthly-bots.svg` exclude those three bots. Items are counted only if they
carry the label today, and an item closed then reopened is treated as open from its last close date.

## Running locally

Requires an authenticated [GitHub CLI](https://cli.github.com/) (`gh auth login` or `GH_TOKEN`):

```bash
./vpa-monthly-activity.sh
```

The SVGs are written to the current directory. Open them directly to see per-month numbers on hover.

## Automation

[`.github/workflows/vpa-metrics.yml`](.github/workflows/vpa-metrics.yml) runs every Monday at
06:00 UTC and can be started manually from the Actions tab. It regenerates the charts, force-pushes
them as a single commit to the `charts` branch, and rewrites the body of issue #1 to link to them.
