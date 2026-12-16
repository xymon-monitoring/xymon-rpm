# Package signing

Packages and repository metadata are signed; every repository in the `.repo`
file sets `gpgcheck=1` and `repo_gpgcheck=1` (`build/mkrepofile.sh`).

## The key

```
Xymon Project (RPM signing key)
RSA 4096, created 2026-07-31, expires 2029-07-30

BD24 FB87 154D 561B 66F6  66DF 639D E923 AA08 904A
```

The public key is `RPM-GPG-KEY-xymon`, here and on the package site. The
fingerprint is also in the README: one served beside the packages proves
nothing alone. The user id has no email, as there is no project mailbox.

## Verifying as a user

`xymon-release` installs the `.repo` file and the key, and is signed with it.
Without it, the `.repo` file points `dnf` at the published key. Either way,
check the fingerprint before you install:

```sh
curl -o /etc/yum.repos.d/xymon.repo https://xymon-monitoring.github.io/xymon-rpm/xymon.repo
gpg --show-keys --with-fingerprint /etc/pki/rpm-gpg/RPM-GPG-KEY-xymon   # with xymon-release
curl -s https://xymon-monitoring.github.io/xymon-rpm/RPM-GPG-KEY-xymon | gpg --show-keys --with-fingerprint
```

## How CI signs

The `publish` job in `.github/workflows/build.yml` imports the key from the
`GPG_PRIVATE_KEY` secret and sets `%_gpg_name`. `build/publish.sh` then signs
every package with `rpm --addsign` (`:70`) and each `repomd.xml` with
`gpg --detach-sign --armor` (`:287-292`); the job signs `xymon-release` last.

Without `GPG_PRIVATE_KEY` the job publishes nothing. The key has **no
passphrase**: it would sit in a second secret beside the key and protect
nothing. Anyone who can read the key or change a workflow here can sign.

## Where the private key lives, and revocation

The copy to renew or revoke from is `rpm-signing/` in
[xymon-monitoring/private](https://github.com/xymon-monitoring/private), with
the revocation certificate (a secret cannot be read back). Others: the
`GPG_PRIVATE_KEY` secret and the generating maintainer's keyring.

**If the key is compromised:** publish the revocation certificate and the new
fingerprint (README, landing page, an announcement), generate a new key into
`GPG_PRIVATE_KEY`, ship an `xymon-release` with the new key, then re-sign and
republish what must stay installable. `xymon-release` carries one key and no
revocation, so each host removes the old one itself:
`rpm -e gpg-pubkey-aa08904a`.

## Renewing before expiry

Expiry stops new signatures only. Renewal keeps the fingerprint, but CI
signs with the copy in its secret, so that must be replaced too.

Run `gpg --edit-key "Xymon Project"`, enter `expire`, choose the new period,
then enter `save`. Then:

```sh
gpg --armor --export "Xymon Project" > RPM-GPG-KEY-xymon
gpg --armor --export-secret-keys "Xymon Project" \
  | gh secret set GPG_PRIVATE_KEY --repo xymon-monitoring/xymon-rpm
```

Commit the public key and bump `Version` in `rpm/xymon-release.spec`.

## Rotating the archive deploy key

The `ARCHIVE_DEPLOY_KEY` SSH key writes to
`xymon-monitoring/xymon-rpm-archive`. It signs nothing and cannot deploy the
site, but every publish starts from what it can write, so treat it as able to
change what users get. It never expires; rotate it when
someone with access leaves, or on suspicion:

```sh
ssh-keygen -t ed25519 -N '' -C 'xymon-rpm publish -> xymon-rpm-archive' -f ./archive-key
gh api -X POST repos/xymon-monitoring/xymon-rpm-archive/keys \
  -f title='xymon-rpm publish (write)' -f key="$(cat ./archive-key.pub)" -F read_only=false
gh secret set ARCHIVE_DEPLOY_KEY --repo xymon-monitoring/xymon-rpm < ./archive-key
# then delete the old key, and the local copies
gh api repos/xymon-monitoring/xymon-rpm-archive/keys --jq '.[] | "\(.id) \(.title) \(.created_at)"'
OLD_ID=12345678    # the old key's id, from the list above
gh api -X DELETE "repos/xymon-monitoring/xymon-rpm-archive/keys/$OLD_ID"
shred -u ./archive-key ./archive-key.pub
```

Add the new key before removing the old, so a publish in between works.

## Generating a replacement key

```sh
cat > keyparams <<'EOF'
Key-Type: RSA
Key-Length: 4096
Key-Usage: sign
Name-Real: Xymon Project (RPM signing key)
Expire-Date: 3y
%no-protection
%commit
EOF
gpg --batch --generate-key keyparams && rm keyparams

gpg --armor --export "Xymon Project" > RPM-GPG-KEY-xymon
gpg --armor --export-secret-keys "Xymon Project" \
  | gh secret set GPG_PRIVATE_KEY --repo xymon-monitoring/xymon-rpm
```

RSA, because EL8's rpm predates reliable EdDSA. The pipe avoids an exported
copy of the private key on disk; the key itself stays in the keyring.

A new key has a new fingerprint: update *The key* above, the README and
`rpm/fingerprint` (shown on the index page by `build/mkindex.sh:16`), and bump
`Version` in `rpm/xymon-release.spec`.
