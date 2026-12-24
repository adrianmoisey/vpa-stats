#!/usr/bin/env bash
# Usage: bash vpa-monthly-activity.sh
# Writes vpa-monthly-activity.svg, vpa-monthly-bots.svg, vpa-backlog.svg,
# vpa-monthly-closed.svg and vpa-time-to-merge.svg in the current directory.
# Requires GitHub CLI authentication (gh auth login or GH_TOKEN).
set -euo pipefail

repo=kubernetes/autoscaler
label=area/vertical-pod-autoscaler
first_month=2017-04  # $(gh api "repos/$repo" --jq '.created_at[0:7]')
last_month=$(date -u +%Y-%m)

# GitHub's repository issues endpoint also returns pull requests.
records=$(gh api --paginate --method GET "repos/$repo/issues" \
  -f state=all -f "labels=$label" -f sort=created -f direction=asc -F per_page=100 \
  --jq '.[] | [
    .created_at[0:7],
    (if has("pull_request") then "pr" else "issue" end),
    .user.login,
    (.created_at | fromdateiso8601),
    (.closed_at // "")[0:7],
    (.pull_request.merged_at // "")[0:7],
    (.pull_request.merged_at | if . then fromdateiso8601 else "" end)
  ] | @tsv')

# Tokens without pull request read access get only issues from this endpoint.
if ! grep -q $'\tpr\t' <<< "$records"; then
  echo "error: no pull requests returned; the token needs pull request read access" >&2
  exit 1
fi

LC_ALL=C awk -F '\t' -v first="$first_month" -v last="$last_month" -v repo="$repo" -v label="$label" '
function month_index(month) {
    return substr(month, 1, 4) * 12 + substr(month, 6, 2) - 1
}
function month_name(month) {
    return sprintf("%04d-%02d", int(month / 12), month % 12 + 1)
}
function sort_numbers(values, count,   i, j, value) {
    for (i = 2; i <= count; i++) {
        value = values[i]
        for (j = i - 1; j >= 1 && values[j] > value; j--)
            values[j + 1] = values[j]
        values[j + 1] = value
    }
}
function median(values, count) {
    return count % 2 ? values[(count + 1) / 2] : (values[count / 2] + values[count / 2 + 1]) / 2
}
function p90(values, count) {
    return values[int((9 * count + 9) / 10)]
}
function begin_chart(file, title, subtitle, count, name, color, peak,   i, x, y, m) {
    out = file
    tick = int((peak + 4) / 5)
    if (tick < 1) tick = 1
    scale = (bottom - top) / (5 * tick)

    print "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 1160 460\" role=\"img\" aria-labelledby=\"title subtitle\" font-family=\"system-ui,sans-serif\">" > out
    print "<rect width=\"1160\" height=\"460\" fill=\"white\"/>" > out
    printf "<text id=\"title\" x=\"30\" y=\"39\" font-size=\"24\" font-weight=\"bold\">%s: %s</text>\n", repo, title > out
    printf "<text id=\"subtitle\" x=\"30\" y=\"64\" font-size=\"14\">%s</text>\n", subtitle > out
    x = 30
    for (i = 1; i <= count; i++) {
        printf "<text x=\"%d\" y=\"92\" font-size=\"14\" fill=\"%s\">%s</text>\n", x, color[i], name[i] > out
        x += length(name[i]) * 8 + 30
    }
    for (i = 0; i <= 5; i++) {
        y = bottom - i * tick * scale
        printf "<line x1=\"%d\" x2=\"%d\" y1=\"%.2f\" y2=\"%.2f\" stroke=\"#d1d5db\"/>\n", left, right, y, y > out
        printf "<text x=\"55\" y=\"%.2f\" text-anchor=\"end\" font-size=\"12\">%d</text>\n", y + 4, i * tick > out
    }
    for (m = start; m <= stop; m++) {
        if (m % 12 == 0) {
            x = left + (m - start) * slot
            printf "<line x1=\"%.2f\" x2=\"%.2f\" y1=\"%d\" y2=\"%d\" stroke=\"#9ca3af\" stroke-dasharray=\"4 4\"/>\n", x, x, top, bottom > out
        }
    }
}
function end_chart(x_label,   m) {
    for (m = start; m <= stop; m++) {
        if (m == start || m % 12 == 0)
            printf "<text x=\"%.2f\" y=\"412\" font-size=\"12\">%d</text>\n", left + (m - start) * slot, int(m / 12) > out
    }
    printf "<text x=\"600\" y=\"443\" text-anchor=\"middle\" font-size=\"13\">%s</text>\n", x_label > out
    print "</svg>" > out
    close(out)
}
function bar_chart(file, title, subtitle, x_label, count, name, color, value, tip,   m, s, peak, bar, x, height) {
    peak = 0
    for (m = start; m <= stop; m++)
        for (s = 1; s <= count; s++)
            if (value[m, s] + 0 > peak) peak = value[m, s] + 0
    begin_chart(file, title, subtitle, count, name, color, peak)
    bar = slot * 0.76 / count
    for (m = start; m <= stop; m++) {
        x = left + (m - start) * slot
        printf "<g><title>%s</title>\n", tip[m] > out
        for (s = 1; s <= count; s++) {
            height = value[m, s] * scale
            printf "<rect x=\"%.2f\" y=\"%.2f\" width=\"%.2f\" height=\"%.2f\" fill=\"%s\"/>\n", x + slot * 0.12 + (s - 1) * bar, bottom - height, bar, height, color[s] > out
        }
        printf "<rect x=\"%.2f\" y=\"%d\" width=\"%.2f\" height=\"%d\" fill=\"transparent\"/></g>\n", x, top, slot, bottom - top > out
    }
    end_chart(x_label)
}
# Months without a value leave a gap in the line.
function line_chart(file, title, subtitle, x_label, count, name, color, value, tip,   m, s, peak, path, pen, x, y) {
    peak = 0
    for (m = start; m <= stop; m++)
        for (s = 1; s <= count; s++)
            if (((m, s) in value) && value[m, s] > peak) peak = value[m, s]
    begin_chart(file, title, subtitle, count, name, color, peak)
    for (s = 1; s <= count; s++) {
        path = ""
        pen = "M"
        for (m = start; m <= stop; m++) {
            if ((m, s) in value) {
                x = left + (m - start + 0.5) * slot
                y = bottom - value[m, s] * scale
                path = path sprintf("%s%.2f %.2f ", pen, x, y)
                pen = "L"
                printf "<circle cx=\"%.2f\" cy=\"%.2f\" r=\"2\" fill=\"%s\"/>\n", x, y, color[s] > out
            } else {
                pen = "M"
            }
        }
        if (path != "")
            printf "<path d=\"%s\" fill=\"none\" stroke=\"%s\" stroke-width=\"2\"/>\n", path, color[s] > out
    }
    for (m = start; m <= stop; m++)
        printf "<g><title>%s</title><rect x=\"%.2f\" y=\"%d\" width=\"%.2f\" height=\"%d\" fill=\"transparent\"/></g>\n", tip[m], left + (m - start) * slot, top, slot, bottom - top > out
    end_chart(x_label)
}
BEGIN {
    bot_series["dependabot[bot]"] = 1
    bot_series["renovate[bot]"] = 2
    bot_series["k8s-infra-cherrypick-robot"] = 3
    bot_name[1] = "Dependabot"; bot_color[1] = "#7c3aed"
    bot_name[2] = "Renovate"; bot_color[2] = "#047857"
    bot_name[3] = "k8s-infra-cherrypick-robot"; bot_color[3] = "#be185d"
}
NF {
    month = month_index($1)
    if ($3 in bot_series) {
        s = bot_series[$3]
        bot_count[month, s]++
        bot_breakdown[month, s, $2]++
        bot_total[s]++
        next
    }

    type = ($2 == "issue") ? 1 : 2
    opened[month, type]++
    opened_total[type]++
    if ($5 != "") {
        closed_month = month_index($5)
        closed_any[closed_month, type]++
        if (type == 1) {
            closed[closed_month, 1]++
            closed_total[1]++
        } else if ($6 != "") {
            merged_month = month_index($6)
            closed[merged_month, 2]++
            closed_total[2]++
            merge_days[merged_month, ++merged_count[merged_month]] = ($7 - $4) / 86400
        } else {
            closed[closed_month, 3]++
            closed_total[3]++
        }
    }
}
END {
    start = month_index(first)
    stop = month_index(last)
    left = 65; right = 1135; top = 123; bottom = 390
    slot = (right - left) / (stop - start + 1)
    period = sprintf("Labeled %s &#183; %s to %s, UTC; latest month is partial", label, first, last)
    humans = period " &#183; excludes Dependabot, Renovate and k8s-infra-cherrypick-robot"

    name[1] = sprintf("Issues (%d total)", opened_total[1]); color[1] = "#2563eb"
    name[2] = sprintf("Pull requests (%d total)", opened_total[2]); color[2] = "#b45309"
    for (m = start; m <= stop; m++)
        tip[m] = sprintf("%s: %d issues, %d pull requests", month_name(m), opened[m, 1], opened[m, 2])
    bar_chart("vpa-monthly-activity.svg", "VPA issues and pull requests opened per month", humans, "Month opened (UTC)", 2, name, color, opened, tip)

    delete name; delete color; delete tip
    for (s = 1; s <= 3; s++) {
        name[s] = sprintf("%s (%d total)", bot_name[s], bot_total[s])
        color[s] = bot_color[s]
    }
    for (m = start; m <= stop; m++) {
        tip[m] = month_name(m)
        for (s = 1; s <= 3; s++)
            tip[m] = tip[m] sprintf("\n%s: %d issues, %d pull requests", bot_name[s], bot_breakdown[m, s, "issue"], bot_breakdown[m, s, "pr"])
    }
    bar_chart("vpa-monthly-bots.svg", "VPA issues and pull requests opened by bots per month", period, "Month opened (UTC)", 3, name, color, bot_count, tip)

    delete name; delete color; delete tip
    color[1] = "#2563eb"; color[2] = "#b45309"
    for (m = start; m <= stop; m++) {
        open_issues += opened[m, 1] - closed_any[m, 1]
        open_prs += opened[m, 2] - closed_any[m, 2]
        backlog[m, 1] = open_issues
        backlog[m, 2] = open_prs
        tip[m] = sprintf("%s %s: %d open issues, %d open pull requests", month_name(m), (m == stop) ? "(now)" : "(end of month)", open_issues, open_prs)
    }
    name[1] = sprintf("Open issues (%d now)", open_issues)
    name[2] = sprintf("Open pull requests (%d now)", open_prs)
    line_chart("vpa-backlog.svg", "VPA open issues and pull requests", humans, "End of month (UTC)", 2, name, color, backlog, tip)

    delete name; delete color; delete tip
    name[1] = sprintf("Issues closed (%d total)", closed_total[1]); color[1] = "#2563eb"
    name[2] = sprintf("Pull requests merged (%d total)", closed_total[2]); color[2] = "#15803d"
    name[3] = sprintf("Pull requests closed without merging (%d total)", closed_total[3]); color[3] = "#dc2626"
    for (m = start; m <= stop; m++)
        tip[m] = sprintf("%s: %d issues closed, %d pull requests merged, %d pull requests closed without merging", month_name(m), closed[m, 1], closed[m, 2], closed[m, 3])
    bar_chart("vpa-monthly-closed.svg", "VPA issues and pull requests closed per month", humans, "Month closed or merged (UTC)", 3, name, color, closed, tip)

    delete name; delete color; delete tip
    for (m = start; m <= stop; m++) {
        count = merged_count[m] + 0
        if (count == 0) {
            tip[m] = sprintf("%s: no pull requests merged", month_name(m))
            continue
        }
        delete sorted
        for (i = 1; i <= count; i++) {
            sorted[i] = merge_days[m, i]
            all_days[++merged_total] = merge_days[m, i]
        }
        sort_numbers(sorted, count)
        time_to_merge[m, 1] = median(sorted, count)
        time_to_merge[m, 2] = p90(sorted, count)
        tip[m] = sprintf("%s: %d pull requests merged; median %.1f days, 90th percentile %.1f days", month_name(m), count, time_to_merge[m, 1], time_to_merge[m, 2])
    }
    name[1] = "Median days to merge"; color[1] = "#15803d"
    name[2] = "90th percentile days to merge"; color[2] = "#7c3aed"
    if (merged_total > 0) {
        sort_numbers(all_days, merged_total)
        name[1] = name[1] sprintf(" (%.1f overall)", median(all_days, merged_total))
        name[2] = name[2] sprintf(" (%.1f overall)", p90(all_days, merged_total))
    }
    line_chart("vpa-time-to-merge.svg", "VPA days from opening to merge", humans, "Month merged (UTC)", 2, name, color, time_to_merge, tip)
}
' <<< "$records"
