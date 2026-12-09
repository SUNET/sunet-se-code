#!/bin/sh -x


if [ -z "$REFRESH_PASSWORD" ]; then
  echo "Environment variable REFRESH_PASSWORD is needed to run container"
  exit 1
fi

if [ -z "$JIRA_PASSWORD" ]; then
  echo "Environment variable JIRA_PASSWORD is needed to run container"
  exit 1
fi

if [ -z "$SERVER_NAME" ]; then
   export SERVER_NAME="sunet.se"
fi

if [ -z "$SSH_PRIVATE_KEY_LOCATION" ]; then
  export SSH_PRIVATE_KEY_LOCATION="/root/.ssh/server_key"
fi

if [ -z "$GIT_SSH_COMMAND" ]; then
  export GIT_SSH_COMMAND="ssh -i $SSH_PRIVATE_KEY_LOCATION -o IdentitiesOnly=yes"
fi

if [ -z "$GITHUB_CONTENT_REPO" ]; then
  export GITHUB_CONTENT_REPO="https://github.com/SUNET/sunet-se-content.git"
fi

if [ -z "$GIT_BRANCH" ]; then
  export GIT_BRANCH="staging"
fi

if [ -z "$REFRESH_USERNAME" ]; then
  export REFRESH_USERNAME="editor"
fi

if [ -z "$JIRA_BASEURL" ]; then
  export JIRA_BASEURL="https://jira-test.sunet.se/rest/api/2"
fi

if [ -z "$JIRA_USERNAME" ]; then
  export JIRA_USERNAME="restsunetweb"
fi

if [ -z "$JIRA_TICKETS_OUTPUT" ]; then
  export JIRA_TICKETS_OUTPUT="/tmp"
fi

if [ -z "$JIRA_PROJECT" ]; then
  export JIRA_PROJECT="TIC"
fi

if [ -z "$MAX_CLOSED_AGE" ]; then
  export MAX_CLOSED_AGE="30d"
fi

if [ -z "$SSL_CERT" ]; then
   export SSL_CERT="/etc/ssl/certs/sunet.se.crt"
fi

if [ -z "$SSL_CERT_KEY" ]; then
   export SSL_CERT_KEY="/etc/ssl/private/sunet.se.key"
fi

ssh-keyscan -t rsa github.com >> /root/.ssh/known_hosts

git clone --branch $GIT_BRANCH --depth 1 $GITHUB_CONTENT_REPO /opt/sunet-se/sunet-se-content

git config --global --add safe.directory /opt/sunet-se/sunet-se-content

cd /opt/sunet-se && source venv/bin/activate

JIRA_VARS='$JIRA_BASEURL $JIRA_USERNAME $JIRA_PASSWORD $JIRA_TICKETS_OUTPUT $JIRA_PROJECT $MAX_CLOSED_AGE'
envsubst "$JIRA_VARS" < /opt/templates/get-jira-issues.sh > /usr/local/bin/get-jira-issues.sh
chmod 755 /usr/local/bin/get-jira-issues.sh

# Fetch the JIRA tickets before the first build, so that it already shows them.
# The site must start also when JIRA does not answer, so a failure here is not fatal.
if ! timeout 300 /usr/local/bin/get-jira-issues.sh; then
  echo "WARNING: could not fetch the JIRA tickets, the site starts without them." >&2
  echo "They will appear the next time update_issues.sh runs." >&2
  # A fetch that fails half way can leave a broken file, and the build would fail on it.
  tickets_file="$JIRA_TICKETS_OUTPUT/tickets.json"
  if [ ! -s "$tickets_file" ] || ! jq -e 'type == "array"' "$tickets_file" > /dev/null 2>&1; then
    rm -f "$tickets_file"
  fi
fi

# Without a first build there is no site to serve, so do not start nginx.
build_log="/tmp/first_build.log"
make pristine > "$build_log" 2>&1
build_status=$?
cat "$build_log"
if [ "$build_status" -ne 0 ]; then
  {
    echo ""
    echo "ERROR: the initial build of the site failed, so the container will not start."
    echo "It is usually an error in the content: branch '$GIT_BRANCH' of $GITHUB_CONTENT_REPO"
    echo "The last lines of the output of 'make pristine' were:"
    echo ""
    tail -n 30 "$build_log" | sed 's/^/    /'
  } >&2
  exit 1
fi

envsubst '$SERVER_NAME $SSL_CERT $SSL_CERT_KEY' < /opt/templates/nginx.conf > /usr/local/openresty/nginx/conf/nginx.conf

envsubst '$GIT_BRANCH $SSH_PRIVATE_KEY_LOCATION' < /opt/templates/update_site.sh > /usr/local/bin/update_site.sh
chmod 755 /usr/local/bin/update_site.sh

HASHED_REFRESH_PASSWORD="$(openssl passwd -apr1 "$REFRESH_PASSWORD")"
export HASHED_REFRESH_PASSWORD

envsubst < /opt/templates/htpasswd > /usr/local/openresty/nginx/conf/.htpasswd
	 
# Start OpenResty
exec start-stop-daemon --start --exec \
  /usr/local/openresty/nginx/sbin/nginx \
  --  -c /usr/local/openresty/nginx/conf/nginx.conf -g 'daemon off;'
