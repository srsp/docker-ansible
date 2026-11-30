FROM debian:13-slim AS build

RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install --no-install-recommends -y \
	binutils python3-pip

COPY requirements.txt /tmp/requirements.txt
# System Python rather than a venv: hosts with ansible_connection=local run modules
# with the discovered /usr/bin/python3, which must see the same libraries.
# --ignore-installed puts every dependency into /usr/local, the only part copied.
# No bytecode: compiling the collections would add about 190 MB.
RUN pip install --break-system-packages --ignore-installed --no-cache-dir --no-compile -r /tmp/requirements.txt
# Non-runtime files shipped inside the collections (docs, test harnesses, lockfiles,
# FILES.json for galaxy verify which fails on PyPI wheels); MANIFEST.json is kept
# for ansible-galaxy collection list.
RUN find /usr/local/lib/python3*/dist-packages/ansible_collections -mindepth 3 -maxdepth 3 \
		\( -name changelogs -o -name 'CHANGELOG.*' -o -name htmlcov -o -name misc \
		   -o -name FILES.json -o -name CONTRIBUTING.md -o -name AGENTS.md \
		   -o -name antsibull-nox.toml -o -name poetry.lock -o -name Pipfile.lock \
		   -o -name yarn.lock -o -name '*.png' \) -exec rm -rf {} + \
	&& find /usr/local/lib/python3*/dist-packages/ansible_collections -type d \
		\( -name molecule -o -name examples \) -prune -exec rm -rf {} + \
	&& find /usr/local/lib/python3*/dist-packages/ansible_collections -type f \
		-name README.md -delete \
	&& find /usr/local/lib -type f \( -name '*.so' -o -name '*.so.*' \) -exec strip --strip-unneeded {} +

FROM debian:13-slim

RUN apt-get update && apt-get dist-upgrade -y \
	&& DEBIAN_FRONTEND=noninteractive TZ=Etc/UTC apt-get install --no-install-recommends -y \
		bzip2 ca-certificates curl git gnupg jq less openssh-client patch python3 python3-pip \
		rsync sshpass tzdata xz-utils \
	&& rm -rf /var/lib/apt/lists/* /var/cache/apt/* \
		/usr/lib/python3.*/test /usr/lib/python3.*/pydoc_data \
	&& find /usr/lib/python3* -name '__pycache__' -exec rm -rf {} + \
	&& find /usr/lib/python3* -type f -name '*.pyc' -delete

RUN mkdir -p /root/.ssh && chmod go-rwx /root/.ssh

COPY --from=build /usr/local/ /usr/local/
# PyPI's certifi ships its own CA list; Debian's used the system store, which also
# holds CAs added with update-ca-certificates.
ENV REQUESTS_CA_BUNDLE=/etc/ssl/certs/ca-certificates.crt
ENV SSL_CERT_DIR=/etc/ssl/certs
COPY --chmod=755 scripts/verify-tools.sh /usr/local/bin/verify-tools
RUN PYTHONDONTWRITEBYTECODE=1 /usr/local/bin/verify-tools && rm -rf /root/.ansible

CMD ["/bin/sh"]
