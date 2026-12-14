# Shared helpers for Quad4 Arch repo tools. Source this file from other scripts.
# shellcheck shell=sh

if [ -n "${QUAD4_LIB_LOADED:-}" ]; then
	return 0
fi
QUAD4_LIB_LOADED=1

quad4_root() {
	CDPATH='' cd -- "$(dirname "$0")/.." && pwd
}

ROOT="${ROOT:-$(quad4_root)}"

log() {
	printf '%s\n' "$*"
}

die() {
	printf 'ERROR: %s\n' "$*" >&2
	exit 1
}

need_cmd() {
	command -v "$1" >/dev/null 2>&1 || die "missing required command: $1"
}

load_repo_conf() {
	# shellcheck disable=SC1091
	. "$ROOT/conf/repo.conf"
	# shellcheck disable=SC1091
	. "$ROOT/conf/ci-pins.env"
	: "${REPO_NAME:?repo.conf missing REPO_NAME}"
	: "${ARCHLINUX_IMAGE:?ci-pins.env missing ARCHLINUX_IMAGE}"
	: "${ARCHLINUX_DIGEST:?ci-pins.env missing ARCHLINUX_DIGEST}"
	: "${COSIGN_VERSION:?ci-pins.env missing COSIGN_VERSION}"
	: "${COSIGN_SHA256:?ci-pins.env missing COSIGN_SHA256}"
	: "${SLSA_VERIFIER_VERSION:?ci-pins.env missing SLSA_VERIFIER_VERSION}"
	if [ "${SLSA_VERIFIER_BUILD:-}" = "1" ]; then
		: "${SLSA_VERIFIER_COMMIT:?ci-pins.env missing SLSA_VERIFIER_COMMIT}"
	else
		: "${SLSA_VERIFIER_SHA256:?ci-pins.env missing SLSA_VERIFIER_SHA256}"
	fi
}

load_pkg_conf() {
	_pkg="$1"
	_conf="$ROOT/pkg/${_pkg}/pkg.conf"
	[ -f "$_conf" ] || die "missing pkg.conf for ${_pkg}"
	KIND=
	GITHUB=
	GIT_URL=
	TAG=
	BRANCH=
	SOURCE_TARBALL=
	CONFLICTS=
	PROVIDES=
	ASSET_x86_64=
	ASSET_aarch64=
	ASSET_armv7h=
	ARCHES=
	VERIFY=
	COSIGN_PUB=
	SLSA_PROVENANCE=
	SLSA_SOURCE_URI=
	INCLUDE_PRERELEASE=
	PYPI_NAME=
	VERSION=
	SHA256SUMS=
	REPLACES=
	APPVER=
	TAG_FILTER=
	VERSION_FROM=
	VERSION_SUFFIX=
	VERSION_SUFFIX_FROM=
	# shellcheck disable=SC1090
	. "$_conf"
	: "${KIND:?${_pkg} pkg.conf missing KIND}"
	case "$KIND" in
	binary)
		: "${GITHUB:?${_pkg} pkg.conf missing GITHUB}"
		;;
	git)
		if [ -z "${GITHUB:-}" ] && [ -z "${GIT_URL:-}" ]; then
			die "${_pkg} pkg.conf missing GITHUB or GIT_URL"
		fi
		;;
	python)
		: "${PYPI_NAME:?${_pkg} pkg.conf missing PYPI_NAME}"
		: "${VERSION:?${_pkg} pkg.conf missing VERSION}"
		;;
	*)
		die "${_pkg}: unknown KIND=$KIND"
		;;
	esac
	export KIND GITHUB GIT_URL TAG BRANCH SOURCE_TARBALL CONFLICTS PROVIDES REPLACES
	export ASSET_x86_64 ASSET_aarch64 ASSET_armv7h ARCHES
	export VERIFY COSIGN_PUB SLSA_PROVENANCE SLSA_SOURCE_URI
	export INCLUDE_PRERELEASE PYPI_NAME VERSION SHA256SUMS
	export APPVER TAG_FILTER VERSION_FROM VERSION_SUFFIX VERSION_SUFFIX_FROM
}

list_packages() {
	for _d in "$ROOT"/pkg/*/pkg.conf; do
		[ -f "$_d" ] || continue
		basename "$(dirname "$_d")"
	done | LC_ALL=C sort
}

pkg_arches_binary() {
	printf '%s\n' x86_64 aarch64 armv7h
}

docker_image() {
	printf '%s@%s' "$ARCHLINUX_IMAGE" "$ARCHLINUX_DIGEST"
}

have_native_makepkg() {
	command -v makepkg >/dev/null 2>&1 && command -v repo-add >/dev/null 2>&1
}
