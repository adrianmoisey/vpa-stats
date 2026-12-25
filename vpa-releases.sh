#!/usr/bin/env bash
# Usage: bash vpa-releases.sh
# Writes vpa-releases.svg in the current directory.
# Requires GitHub CLI authentication (gh auth login or GH_TOKEN).
set -euo pipefail

repo=kubernetes/autoscaler

# The repository also releases Cluster Autoscaler and Helm charts, which this pattern skips.
# The two oldest VPA tags have no patch number.
releases=$(gh api --paginate --method GET "repos/$repo/releases" -F per_page=100 \
  --jq '.[] | select(.draft | not)
    | (.published_at | fromdateiso8601) as $published
    | .published_at[0:10] as $date
    | .tag_name
    | capture("^vertical-pod-autoscaler-(?<major>[0-9]+)[.](?<minor>[0-9]+)([.](?<patch>[0-9]+))?$")
    | [.major, .minor, (.patch // "0"), $published, $date] | @tsv' |
  sort -n -k1,1 -k2,2 -k3,3)

if [[ -z $releases ]]; then
  echo "error: no VPA releases returned" >&2
  exit 1
fi

LC_ALL=C awk -F '\t' -v now="$(date -u +%s)" -v today="$(date -u +%F)" -v repo="$repo" '
function x_of(time) {
    return left + (time - start) * (right - left) / (now - start)
}
# Days since 1970-01-01 for January 1 of the given year.
function year_start(year,   y) {
    y = year - 1
    return (y * 365 + int(y / 4) - int(y / 100) + int(y / 400) - 719162) * 86400
}
{
    line = $1 "." $2
    if (line != minor[minors]) {
        minor[++minors] = line
        first_time[minors] = $4
        first_date[minors] = $5
    }
    n = ++patches[minors]
    version[minors, n] = line "." $3
    time[minors, n] = $4
    date[minors, n] = $5
    if (start == "" || $4 < start) {
        start = $4
        start_year = substr($5, 1, 4)
    }
}
END {
    maintained = 3  # Upstream maintains release branches for this many minor releases.
    left = 365; right = 1135; top = 150; row = 26
    bottom = top + minors * row
    height = bottom + 50
    green = "#15803d"; gray = "#6b7280"

    out = "vpa-releases.svg"
    printf "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 1160 %d\" role=\"img\" aria-labelledby=\"title subtitle\" font-family=\"system-ui,sans-serif\">\n", height > out
    printf "<rect width=\"1160\" height=\"%d\" fill=\"white\"/>\n", height > out
    printf "<text id=\"title\" x=\"30\" y=\"39\" font-size=\"24\" font-weight=\"bold\">%s: VPA releases</text>\n", repo > out
    printf "<text id=\"subtitle\" x=\"30\" y=\"64\" font-size=\"14\">Older versions end at the next minor release, or at their last patch if later; the newest %d run to today &#183; as of %s, UTC</text>\n", maintained, today > out

    printf "<rect x=\"30\" y=\"82\" width=\"24\" height=\"12\" rx=\"3\" fill=\"%s\" fill-opacity=\"0.35\"/>\n", green > out
    printf "<text x=\"62\" y=\"93\" font-size=\"14\">Newest %d minor versions</text>\n", maintained > out
    printf "<rect x=\"260\" y=\"82\" width=\"24\" height=\"12\" rx=\"3\" fill=\"%s\" fill-opacity=\"0.35\"/>\n", gray > out
    print "<text x=\"292\" y=\"93\" font-size=\"14\">Older minor versions</text>" > out
    printf "<circle cx=\"472\" cy=\"88\" r=\"4.5\" fill=\"%s\"/>\n", gray > out
    print "<text x=\"485\" y=\"93\" font-size=\"14\">Release (minor or patch)</text>" > out

    printf "<g font-size=\"13\" font-weight=\"bold\"><text x=\"30\" y=\"%d\">Version</text><text x=\"100\" y=\"%d\">Released</text><text x=\"195\" y=\"%d\">Latest patch</text></g>\n", top - 12, top - 12, top - 12 > out

    # Newest version first.
    for (i = minors; i >= 1; i--) {
        y = top + (minors - i) * row
        if ((minors - i) % 2 == 0)
            printf "<rect x=\"20\" y=\"%d\" width=\"%d\" height=\"%d\" fill=\"#f3f4f6\"/>\n", y, right - 20, row > out
    }
    for (year = start_year + 1; year_start(year) <= now; year++) {
        x = x_of(year_start(year))
        printf "<line x1=\"%.2f\" x2=\"%.2f\" y1=\"%d\" y2=\"%d\" stroke=\"#9ca3af\" stroke-dasharray=\"4 4\"/>\n", x, x, top, bottom > out
        # Leave out a label that would run past the right edge.
        if (x + 30 <= 1160)
            printf "<text x=\"%.2f\" y=\"%d\" text-anchor=\"middle\" font-size=\"12\">%d</text>\n", x, bottom + 20, year > out
    }

    for (i = minors; i >= 1; i--) {
        y = top + (minors - i) * row
        middle = y + row / 2
        n = patches[i]
        if (i + maintained <= minors) {
            color = gray
            if (time[i, n] > first_time[i + 1]) {
                end = time[i, n]
                status = sprintf("ended %s with %s, its last patch", date[i, n], version[i, n])
            } else {
                end = first_time[i + 1]
                status = sprintf("ended %s, when %s was released", first_date[i + 1], minor[i + 1])
            }
        } else {
            color = green
            end = now
            status = sprintf("one of the newest %d minor versions", maintained)
        }
        printf "<g font-size=\"13\"><text x=\"30\" y=\"%.1f\" font-weight=\"bold\" fill=\"%s\">%s</text><text x=\"100\" y=\"%.1f\">%s</text><text x=\"195\" y=\"%.1f\">%s (%s)</text></g>\n", middle + 4.5, color, minor[i], middle + 4.5, first_date[i], middle + 4.5, version[i, n], date[i, n] > out
        x = x_of(first_time[i])
        printf "<rect x=\"%.2f\" y=\"%.1f\" width=\"%.2f\" height=\"14\" rx=\"3\" fill=\"%s\" fill-opacity=\"0.35\"><title>%s: released %s; %s</title></rect>\n", x, middle - 7, x_of(end) - x, color, minor[i], first_date[i], status > out
        # The outline in the row color keeps year lines from crossing the label.
        printf "<text x=\"%.2f\" y=\"%.1f\" text-anchor=\"end\" font-size=\"13\" font-weight=\"bold\" fill=\"%s\" stroke=\"%s\" stroke-width=\"4\" paint-order=\"stroke\">%s</text>\n", x - 9, middle + 4.5, color, (minors - i) % 2 ? "white" : "#f3f4f6", minor[i] > out
        for (p = 1; p <= n; p++)
            printf "<circle cx=\"%.2f\" cy=\"%.1f\" r=\"4.5\" fill=\"%s\" stroke=\"white\"><title>%s: %s</title></circle>\n", x_of(time[i, p]), middle, color, version[i, p], date[i, p] > out
    }
    print "</svg>" > out
    close(out)
}
' <<< "$releases"
