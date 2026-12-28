# Sourced by the native Flutter build scripts. Keep branch and tag names
# out of the binary. This describes the build, even if it is promoted later.
case "${GITHUB_REF:-}" in
    refs/heads/stable|refs/heads/macos-stable) analytics_track=stable ;;
    refs/tags/v*-beta.*) analytics_track=beta ;;
    refs/heads/main) analytics_track=development ;;
    *) analytics_track=unknown ;;
esac
analytics_variant="$1"
if [[ "$analytics_variant" == android ]]; then
    analytics_variant=playstore
fi
analytics_flags=(
    "--dart-define=AUTHPASS_DISTRIBUTION=$analytics_variant"
    "--dart-define=AUTHPASS_RELEASE_TRACK=$analytics_track"
)
