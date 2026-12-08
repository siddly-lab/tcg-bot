#!/bin/sh
# Runs inside the updater container. Every 5 minutes: pull the latest code from GitHub, then
#  - restart the bot when its code changed (daily price commits don't restart it),
#  - rebuild it when its Dockerfile changed (a restart would keep the old image),
#  - re-run this script when the script itself changed.
DIR="${REPO_DIR:-/repo}"
apk add --no-cache git docker-cli docker-cli-compose >/dev/null 2>&1
git config --global --add safe.directory "$DIR"
LOG="$DIR/deploy/update.log"
while true; do
  cd "$DIR" || exit 1
  if git fetch -q origin main 2>>"$LOG"; then
    CHANGED=$(git diff --name-only HEAD origin/main)
    if [ -n "$CHANGED" ]; then
      git reset -q --hard origin/main
      if echo "$CHANGED" | grep -qE '^(bot/Dockerfile|docker-compose.yml)$'; then
        if [ "$DIR" != "/repo" ]; then
          docker compose -p tcg-bot --project-directory "$DIR" -f "$DIR/docker-compose.yml" up -d --build --no-deps tcg-bot >>"$LOG" 2>&1 \
            && echo "$(date) bot rebuilt with its new setup" >> "$LOG"
        else
          echo "$(date) the bot's setup changed: re-run the install command once to rebuild it" >> "$LOG"
        fi
      elif echo "$CHANGED" | grep -q '^bot/'; then
        docker restart tcg-bot >/dev/null && echo "$(date) bot restarted with the latest code" >> "$LOG"
      fi
      if echo "$CHANGED" | grep -q '^deploy/updater-loop.sh$'; then
        echo "$(date) updater script changed, starting the new version" >> "$LOG"
        exec sh "$DIR/deploy/updater-loop.sh"
      fi
    fi
  else
    echo "$(date) couldn't reach GitHub, will try again" >> "$LOG"
  fi
  tail -n 200 "$LOG" > "$LOG.tmp" 2>/dev/null && mv "$LOG.tmp" "$LOG"
  sleep 300
done
