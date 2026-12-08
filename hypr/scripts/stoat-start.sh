#!/usr/bin/env bash
# Start Stoat minimised to the tray, but only once its web app is reachable.
#
# Stoat is an Electron app that loads its web UI exactly once at startup
# (https://stoat.chat/app) and never retries. If it is started at login before
# DNS/network is ready, the load fails and the window stays blank forever.
# Because Stoat is single-instance, every later "launch" then just re-shows
# that same blank window, so it looks like the app refuses to start.
#
# Wait (up to ~2 minutes) for the endpoint, then start it hidden as before.

for _ in $(seq 1 60); do
    if curl -sf -o /dev/null --max-time 4 https://stoat.chat/app; then
        break
    fi
    sleep 2
done

exec stoat-desktop --hidden
