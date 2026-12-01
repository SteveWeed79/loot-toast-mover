#!/bin/bash
# Stops a workflow unless it is running on what the repository's default branch holds.
#
#   DEFAULT_BRANCH=main tools/require_default_branch.sh
#
# Sending the English to CurseForge deletes every phrase it does not send, translations and
# all (see tools/upload_translations.sh). Run from a feature branch, or from a tag on one, it
# would wipe translators' work for any string that branch has renamed or dropped, even if the
# rest of the run then failed. The Release and Translations workflows call this first.
#
# A branch run (workflow_dispatch) has to be on the default branch itself. A tag push has to
# point at a commit the default branch already contains. GITHUB_REF is set by Actions.

set -euo pipefail

: "${DEFAULT_BRANCH:?DEFAULT_BRANCH must name the default branch of the repository}"
: "${GITHUB_REF:?GITHUB_REF must name the ref this run is for}"

case "$GITHUB_REF" in
	refs/heads/*)
		branch="${GITHUB_REF#refs/heads/}"
		if [ "$branch" != "$DEFAULT_BRANCH" ]; then
			echo "::error::Run this from $DEFAULT_BRANCH, not $branch. Merge the branch first."
			exit 1
		fi
		;;
	refs/tags/*)
		tag="${GITHUB_REF#refs/tags/}"
		if ! git fetch --no-tags --quiet origin "refs/heads/$DEFAULT_BRANCH"; then
			echo "::error::Could not fetch $DEFAULT_BRANCH to check $tag against it."
			exit 1
		fi
		if ! git merge-base --is-ancestor HEAD FETCH_HEAD; then
			echo "::error::$tag points at a commit that is not on $DEFAULT_BRANCH. Merge it, then tag."
			exit 1
		fi
		;;
	*)
		echo "::error::Unexpected ref $GITHUB_REF."
		exit 1
		;;
esac

echo "Running from $DEFAULT_BRANCH."
