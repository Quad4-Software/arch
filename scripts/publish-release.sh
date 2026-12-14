#!/bin/sh
# Upload per-arch repo trees to rolling GitHub Releases named pkg-$arch.
# Existing releases are updated in place. Rolling tags only need to exist,
# so they are created when missing and otherwise left alone.
# Requires immutable releases to be disabled for this repository.

set -eu

ROOT="$(CDPATH='' cd -- "$(dirname "$0")/.." && pwd)"
# shellcheck disable=SC1091
. "$ROOT/scripts/lib.sh"
load_repo_conf

need_cmd gh
need_cmd sha256sum
GH_TOKEN="${GH_TOKEN:-${GITHUB_TOKEN:-}}"
: "${GH_TOKEN:?GH_TOKEN or GITHUB_TOKEN is required}"
: "${GITHUB_REPOSITORY:?GITHUB_REPOSITORY is required}"
export GH_TOKEN

PREFIX="${RELEASE_PREFIX:-pkg}"
TARGET="${GITHUB_SHA:-${GITHUB_REF_NAME:-master}}"

ensure_rolling_tag() {
	tag="$1"
	if ! gh api "repos/${GITHUB_REPOSITORY}/git/ref/tags/${tag}" >/dev/null 2>&1; then
		gh api --method POST "repos/${GITHUB_REPOSITORY}/git/refs" \
			-f ref="refs/tags/${tag}" -f sha="$TARGET" >/dev/null
	fi
}

write_wanted_names() {
	assets="$1"
	wanted="$2"
	: >"$wanted"
	for file in $assets; do
		basename "$file" >>"$wanted"
	done
}

fetch_existing_assets() {
	tag="$1"
	existing="$2"
	: >"$existing"
	gh release view "$tag" --repo "$GITHUB_REPOSITORY" \
		--json assets --jq '.assets[] | [.name, .apiUrl, (.digest // "")] | @tsv' >"$existing"
}

delete_stale_assets() {
	existing="$1"
	wanted="$2"
	while read -r name api_url _digest; do
		[ -n "$name" ] || continue
		if ! grep -Fqx -- "$name" "$wanted"; then
			log "removing stale asset $name"
			gh api --method DELETE "${api_url#https://api.github.com/}" >/dev/null
		fi
	done <"$existing"
}

upload_changed_assets() {
	tag="$1"
	assets="$2"
	existing="$3"
	for file in $assets; do
		name="$(basename "$file")"
		sha="sha256:$(sha256sum "$file" | awk '{print $1}')"
		old_sha="$(awk -F '\t' -v n="$name" '$1 == n {print $3; exit}' "$existing")"
		if [ "$old_sha" = "$sha" ]; then
			log "keeping $name"
		else
			log "uploading $name"
			gh release upload "$tag" "$file" --repo "$GITHUB_REPOSITORY" --clobber
		fi
	done
}

upload_arch() {
	arch="$1"
	dir="$ROOT/repo/$arch"
	[ -d "$dir" ] || die "missing repo/$arch"
	tag="${PREFIX}-${arch}"
	notes="$(mktemp)"
	wanted="$(mktemp)"
	existing="$(mktemp)"
	printf '%s\n' "Pacman database and packages for ${arch}." >"$notes"
	printf '%s\n' "Server = https://github.com/${GITHUB_REPOSITORY}/releases/download/${tag}" >>"$notes"

	assets="$(find "$dir" -maxdepth 1 \( -type f -o -type l \) ! -name '*.old' ! -name '*.old.sig' | LC_ALL=C sort)"
	[ -n "$assets" ] || die "no assets under repo/$arch"
	write_wanted_names "$assets" "$wanted"

	if gh release view "$tag" --repo "$GITHUB_REPOSITORY" >/dev/null 2>&1; then
		log "updating release $tag"
		gh release edit "$tag" \
			--repo "$GITHUB_REPOSITORY" \
			--title "$tag" \
			--notes-file "$notes" \
			--latest=false >/dev/null
		fetch_existing_assets "$tag" "$existing"
	else
		ensure_rolling_tag "$tag"
		log "creating release $tag"
		# Create the tag first. Creating it through the release API can require
		# workflow scope when the target commit changes GitHub Actions files.
		gh release create "$tag" \
			--repo "$GITHUB_REPOSITORY" \
			--title "$tag" \
			--notes-file "$notes" \
			--latest=false
	fi

	delete_stale_assets "$existing" "$wanted"
	upload_changed_assets "$tag" "$assets" "$existing"
	rm -f "$notes" "$wanted" "$existing"
}

if [ $# -gt 0 ]; then
	arches="$*"
else
	arches=""
	for d in "$ROOT"/repo/*; do
		[ -d "$d" ] || continue
		arches="$arches $(basename "$d")"
	done
fi
[ -n "$arches" ] || die "repo/ has no architecture directories"

for arch in $arches; do
	upload_arch "$arch"
done
