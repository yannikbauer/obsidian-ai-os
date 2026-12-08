#!/bin/sh
# SessionStart: offer the guided setup on a fresh install, or offer to continue it.
#
# Why: the 2026-12-04 install test showed every setup step works once the newcomer asks
# for it, and that a newcomer does not know what to ask. A fresh session is the one moment
# the OS can speak first, so the offer is made there.
#
# Speaks when either holds:
#   - config/onboarding.local exists and has a step still `pending`  -> start / continue
#   - no progress file, and me.md still carries the template placeholder -> start
# Silent otherwise: an install with a filled me.md and no progress file (the usual state
# of anyone who set up before guided onboarding existed), and one where every step is done
# or skipped. A step the user skipped is never offered again by this hook.
#
# It offers, it runs nothing: one context line, and the onboarding skill does the work.
# AIOS_UNATTENDED=1 silences it, like the other session-start nudges.
. "$(dirname "$0")/lib.sh"

[ -n "${AIOS_UNATTENDED:-}" ] && exit 0

PROGRESS="$AIOS_DIR/config/onboarding.local"
ME="$AIOS_DIR/me.md"

if [ -f "$PROGRESS" ]; then
  NEXT=$(sed -n 's/^[[:space:]]*\([a-z-]*\)[[:space:]]*=[[:space:]]*pending[[:space:]]*$/\1/p' "$PROGRESS" | head -1)
  [ -n "$NEXT" ] || exit 0
  if grep -Eq '^[[:space:]]*[a-z-]+[[:space:]]*=[[:space:]]*(done|skipped)' "$PROGRESS"; then
    MSG="The guided setup of this AI OS is part-way through; the next step is '$NEXT' (progress in config/onboarding.local). If the user is here and this is not an unattended scheduled run, offer once, in one line at the top of your first reply, to continue it (e.g. \"Want to continue the setup where we left off? Say *continue setup*.\"). If their message was only a greeting, that offer is your whole reply: no second greeting or open question. Otherwise, after the offer, do what they asked. On a yes, run the onboarding skill. Don't raise it again this session."
  else
    MSG="This AI OS is freshly installed and its guided setup has not started (config/onboarding.local: all steps pending). If the user is here and this is not an unattended scheduled run, offer it once, in one plain line at the top of your first reply (e.g. \"Welcome! I can walk you through a short guided setup, one small step at a time. Start now?\"). If their message was only a greeting, that offer is your whole reply: no second greeting or open question. Otherwise, after the offer, do what they asked. On a yes, run the onboarding skill. Don't raise it again this session."
  fi
elif [ -f "$ME" ] && grep -Fq '<YOUR NAME>' "$ME"; then
  MSG="This AI OS looks freshly installed: me.md is still the blank template. If the user is here and this is not an unattended scheduled run, offer the guided setup once, in one plain line at the top of your first reply (e.g. \"Welcome! I can walk you through a short guided setup, one small step at a time. Start now?\"). If their message was only a greeting, that offer is your whole reply: no second greeting or open question. Otherwise, after the offer, do what they asked. On a yes, run the onboarding skill. Don't raise it again this session."
else
  exit 0
fi

"$JQ" -n --arg m "$MSG" '{hookSpecificOutput:{hookEventName:"SessionStart",additionalContext:$m}}'
exit 0
