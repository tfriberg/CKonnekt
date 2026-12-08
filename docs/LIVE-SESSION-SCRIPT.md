# The live session script

One sitting, the phone in hand, the second phone and the second number
within reach. Every step says what to do, what to look at, and what it
leaves behind.

The steps are in the order of risk. The texts come first, because they are
the only ones that reach somebody, and because the question about the
Monday text is about them. The notifications come next, because they
interrupt. Everything else is harmless and can be done in any order. The
log out and back in comes last, because it ends the sitting.

**The script is a draft.** Read it through, correct anything that is wrong
for this room or this phone, and say what to change. Nothing runs until it
is agreed.

**The only numbers this session may use are the user's own number, +46 70 265
57 11, and the wife's number.** No other conversation may be opened, typed
into, or messaged — not even to look. The conversation list holds the whole
family and the whole business, and a text is a text to a person. This rule
was given on 2026-12-08, after a conversation was opened by mistake while
checking a screen.

## Before the first step

The agent does this, not the user:

1. The debug build is installed (`./build.sh --debug`). The debug build is
   the one that writes the log, and the log is how a send from the Mac is
   told apart from a send from the phone.
2. The app is started with `--session-check` and the real store, so the
   report shows what the app can see:
   `~/Applications/CKonnekt.app/Contents/MacOS/CKonnekt --session-check`
   The report lands in
   `~/Library/Application Support/CKonnekt/Session/session-check.json`
   and is refreshed every two seconds.
3. Two watchers are running:
   - the Dashboard's link state, so every line that says the phone came or
     went is written down with the time,
   - Notification Center, so every banner that arrives is written down with
     the time.

   Both are one program: `swift tools/session-watch.swift`. It reads the
   app's own report for the link state, and the debug log for what came in
   and went out. It writes to
   `~/Library/Application Support/CKonnekt/Session/watchers.log`, and it
   holds no message text.

The user does this:

4. The phone is on the same network as the Mac, KDE Connect is on, and the
   phone shows the Mac as paired.
5. The phone's Telephony plugin is on, with the **Phone** and **Call log**
   permissions.
6. The phone's Contacts permission is on, and the phone has been told, per
   device, that it may send its contacts to this Mac.
7. The number for the texts is ready: **+46 70 265 57 11**. That is the
   user's own number, and it is not the number of the phone that runs KDE
   Connect. A text to the phone's own number comes back as an incoming
   message on the phone, so the phone's own copy of it can never confirm
   the bubble, and the test cannot tell a send from a re-send.
8. **Only two numbers may be used in this session: the user's own number,
   +46 70 265 57 11, and the wife's number.** No other conversation is
   opened, typed into, or messaged, and no other conversation is even
   selected while a step is running.
9. The second phone is **not** here today, so the call test (T-16) is
   skipped and the story stays open.

## Group A — the texts

### A1. A text goes out and comes back (T-07)

**This reaches the phone, and it reaches another person.**

1. Open **Messages** on the Mac, pick the conversation with **+46 70 265 57
   11**, and write a text with a word in it that is easy to recognise, such
   as `T-07 1045`. Send it.
2. The bubble must say **Sent from Mac** at once.
3. The phone must receive it within a few seconds.
4. When the phone's provider reports the text, the bubble must say
   **Android reported sent**.
5. The text must arrive once at +46 70 265 57 11.

**Pass:** the bubble changes to **Android reported sent**, and the text
arrived once.
**Fail:** the bubble stays **Sent from Mac**, or the phone never gets it, or
the text arrives twice.

### A2. A text that never leaves (T-08)

**This reaches the phone, and it reaches another person.**

1. Turn the phone's WiFi off.
2. Wait until the Mac knows the phone is gone: the device card says
   **Offline**. The link notices a phone that vanishes in about a minute.
3. Write a text in the same conversation, with a word in it that is easy to
   recognise, such as `T-08 1050`, and send it.
4. The bubble must wait for the phone. It says **Waiting for the phone** at
   once, and **Do not send** is offered.
5. Turn the phone's WiFi back on.
6. The Mac must reach the phone. The phone's address has usually changed, so
   this is the step that finds the phone by the name it announces.
7. The bubble must go out by itself, exactly once, and end as **Android
   reported sent**.
8. The text must arrive once at +46 70 265 57 11.

**Pass:** the text waits, goes out when the phone is back, is confirmed, and
arrived once.
**Fail:** the text is lost, or it goes out twice, or it arrives twice.

### A3. The question from Monday

The question was why a text written on Monday 30 November at 10:03 reached
its recipient three more times. The answer was that the old build had three
ways of sending a text again on its own, and all three are gone.

The agent answers it from the evidence of A1 and A2:

- the log shows how many times the Mac put a text on the wire
  (`sending kdeconnect.sms.request`),
- the report shows how many times the app sent each text, and how many of
  the phone's own copies carry the same words,
- the phone's Messages app shows how many copies the phone holds.

**Pass:** the log shows one send per text, and the phone holds one copy.
**Fail:** the log shows more than one send, or the phone holds more copies
than the Mac sent.

## Group B — the notifications

### B1. An alert arrives, and the reply lands (T-03)

1. On the phone, send yourself a message, or have the second phone send
   one.
2. The alert must appear in Notification Center within a second, with the
   app's name as the subtitle and the body as the text.
3. Reply from the Notification Center. The reply must arrive on the phone.

**Pass:** the alert shows and the reply lands.
**Fail:** the alert does not show, or the reply does not arrive.

### B2. A notification is dismissed on both sides (T-05)

1. An alert arrives on the phone.
2. Dismiss it on the Mac.
3. The alert must be gone from the phone's shade, and the Mac's copy gone
   from Notification Center.

**Pass:** the alert is gone from both.
**Fail:** the alert is still in the phone's shade, or the Mac's copy stays.

### B3. The alert's own buttons (T-06)

The buttons come from the alert of **another app** on the phone. The phone's
own KDE Connect notification is never sent to the Mac — the Android plugin
skips its own package — so it carries no buttons either.

What arrives is the title of an action the alert itself carries, such as
**Mark as read**, **Archive** or **Snooze**. An action that opens a screen
(such as **Answer** on Android 12 and later) never arrives, and a direct
reply comes on its own as a reply field, which the Mac answers with
`kdeconnect.notification.reply`.

1. On the phone, let an alert arrive from an app that has buttons, or share
   one with KDE Connect. A chat app with a quick reply is the one that gives
   a reply field.
2. The buttons must show in Notification Center.
3. Pressing one must do what it says on the phone.

**Pass:** the buttons show, and pressing one does what it says.
**Fail:** the buttons do not show, or pressing one does nothing.

### B4. A secret stays hidden (T-04)

The phone's own messaging app marks its alerts as sensitive, and Android
hides the text of such an alert from every app that listens, the stock
desktop client included. So the test needs an alert from an app that does
not hide its content.

The phone can also be told, in its own KDE Connect settings, to leave the
content of one app out. Then the Mac gets the app's name and its buttons,
but no title and no text. That is the phone's choice and it is not CKonnekt's
to undo.

1. Turn **Hide codes and passwords** on in Settings > Notifications.
2. Let an alert arrive that carries a one-time code, from an app that does
   not mark it sensitive.
3. The code must be shown as dots, in Notification Center and in the app's
   own list.
4. One alert at a time can be shown in full, and the code can still be
   copied.
5. Turn **Hide codes and passwords** off and let the same kind of alert
   arrive again. The code must be shown as the phone sent it.

**Pass:** the code shows as sent with the switch off, as dots with it on,
and it can be copied either way.
**Fail:** the code is hidden when the switch is off, or it cannot be copied.

## Group C — the phone answers the Mac

### C1. The phone is located (T-12)

**The phone rings.**

1. Press **Locate** on the device card.
2. The phone must ring.
3. The button must say **Locating** while it does.
4. The phone must show a banner titled **Found it**. Swiping that banner
   away must stop the sound.

**Pass:** the phone rings, the button says **Locating**, the banner shows,
and swiping it away stops the sound.
**Fail:** the phone does not ring, the button does not say **Locating**, the
banner does not show, or the sound cannot be stopped.

### C2. The ringer is muted (T-13)

**The phone's ringer is muted.**

1. On the Calls page, press **Mute Ringer**.
2. The phone's ringer must go quiet, and the button must say it is muted.

**Pass:** the ringer goes quiet and the button says it is muted.
**Fail:** the phone keeps ringing, or the button does not say so.

### C3. A ping reaches the other side (T-21)

**The Mac's ping reaches the phone.**

1. On the phone, open KDE Connect and use its **Send ping** action.
2. The Mac must show a notification with the name of the phone as the title
   and **Ping!** as the text.
3. On the Mac, choose **Device ▸ Ping**. The command names the phone it
   pings.
4. The phone must show its own ping notification.

**Pass:** the ping shows on the other side, both ways.
**Fail:** nothing shows, or the Mac says it pinged and the phone heard
nothing.

### C4. The phone is called again by hand (T-22)

1. Turn the phone's WiFi off and wait until the card says **Offline**.
2. Press **Reconnect** on the device card, or in the Device menu.
3. The phone must be found and connected, even when its address is not the
   one the Mac had before.

**Pass:** the card goes back to **Connected**.
**Fail:** the card stays **Offline**.

## Group D — files and the clipboard

### D1. A file goes to the phone (T-09)

**The phone receives a file.**

1. Drop a file on the menu bar icon, or send one from the Files page. A
   small text file is the easiest one to check.
2. The transfer must show progress and then finish.
3. The phone must have the file, in the place the app says it went.

**Pass:** the transfer finishes and the file is there.
**Fail:** the transfer stops short, or the file is not there.

### D2. A file comes from the phone (T-10)

1. Send a file to the Mac from the phone's KDE Connect share menu.
2. The Mac must show it on the Files page, and it must open with the
   contents it had on the phone.

**Pass:** the file shows with its name and its size, and it opens.
**Fail:** nothing shows, or the file opens empty, or as another file.

### D3. The clipboard goes both ways (T-11)

1. Copy a piece of text on the Mac, ask for it on the phone with KDE
   Connect's **Send clipboard** action, and paste it there.
2. Copy a piece of text on the phone, and paste it on the Mac.
3. Copy an image on the Mac and send it the same way. The Android clipboard
   plugin reads text only, so the image must arrive as a shared file.

**Pass:** the text pasted on the phone is the text copied on the Mac, the
text pasted on the Mac is the text copied on the phone, and the image
arrives on the phone as a file.
**Fail:** either side pastes something else, nothing arrives, or the image
arrives as text.

## Group E — what the phone holds

### E1. The phone's files (T-14)

1. Open **Phone Files**.
2. The places must list the phone's storage.
3. A folder must open, and a file must be pulled to the Mac.

**Pass:** the places list the storage, a folder opens, and a file is pulled
with the contents it had on the phone.
**Fail:** the list is empty, a folder does not open, or the file arrives
empty, or as another file.

### E2. The phone's contacts (T-15)

1. Open **Contacts**.
2. The phone's contacts must be there, a thousand of them if the phone has
   that many.
3. A search for a surname must find the Mac user's own contact first, when
   the phone has two people with that surname.

**Pass:** the contacts are there, a search finds them, and the right contact
comes first.
**Fail:** the list is empty, a search finds nothing, or the wrong contact
comes first.

### E3. The calls that came in (T-16)

**Skipped today: the second phone is not here.** The Calls page stays
unverified and the story stays open.

## Group F — the Mac's own parts

### F1. The menu bar and the window (T-20)

1. Open CKonnekt from the menu bar. The window must come forward and take
   the focus.
2. Close the window. The app must stay in the menu bar, with no Dock icon.
3. Open it again from the menu bar. The Dock icon must come back.

**Pass:** the window comes forward, closing it leaves the app in the menu
bar with no Dock icon, and opening it again brings the Dock icon back.
**Fail:** the window does not come forward, the app leaves the menu bar or
keeps its Dock icon, or the Dock icon does not come back.

### F2. The pointer and the keyboard (T-17)

**The Mac asks for the Accessibility permission. Give it.**

1. From the phone's KDE Connect remote control, move the pointer.
2. The pointer on the Mac must move with it, relative and absolute.
3. Click, double-click, right-click, drag and scroll must all work.
4. Type on the phone's keyboard. The text must appear in the focused Mac
   application, with the modifiers right.

**Pass:** the pointer moves both ways, every action works, and the typed text
lands in the focused Mac application with the modifiers right.
**Fail:** the pointer does not move, an action does nothing, or the text
lands in the wrong place, or with the wrong modifiers.

### F3. Presenter and media keys (T-18)

1. The presentation pointer must follow the phone, stay above other windows
   without taking the focus, and go away when the phone stops it.
2. The presenter buttons for previous, next, fullscreen, escape and zoom
   must work.
3. Play, pause, play/pause, next and previous must control whatever is
   playing on the Mac.

**Pass:** the pointer follows, stays above other windows without taking the
focus, and goes away when the phone stops it, and every button and key does
what it says.
**Fail:** the pointer does not follow, takes the focus, or stays, or a
button or a key does nothing.

### F4. The link comes back on its own (T-01)

1. Turn the phone's WiFi off.
2. Wait until the card says **Offline**.
3. Turn the WiFi back on.
4. The card must say **Connected** again, with no action on the Mac.

**Pass:** the card goes Offline and back to Connected by itself.
**Fail:** the card stays Offline until **Reconnect** is pressed.

### F5. The Mac survives a restart (T-02)

1. Quit CKonnekt with Command-Q.
2. Open it again.
3. The phone must be found and paired again, with no key to compare.

**Pass:** the phone comes back on its own.
**Fail:** the phone has to be paired from scratch.

### F6. The app starts at login (T-19) — last

**This ends the sitting: the Mac is logged out and back in.**

1. Turn on **Start at login** in Settings > General.
2. Log out and back in.
3. The app must be running without being opened by hand.

**Pass:** the app is there after the login.
**Fail:** it has to be opened by hand.

## After the session

The agent does this:

1. Read the report:
   `~/Library/Application Support/CKonnekt/Session/session-check.json`
   Every required check must hold. A failed check is a bug, not a note.
2. Read the log:
   `~/Library/Application Support/CKonnekt/Logs/ckonnekt-debug.log`
   Count the sends of texts, and look for a text that went on the wire
   twice.
3. Read the watchers:
   `~/Library/Application Support/CKonnekt/Session/watchers.log`
   The link state and the banners, with their times.
4. Read the store, for the texts the session wrote, and for the phone's own
   copies of them.
5. Write the results into `docs/LIVE-TEST-RESULTS.md`, with the bodies left
   out, and tick the stories in `docs/STORIES.md` that now hold.

The user does this:

6. Says which steps passed and which did not. The agent cannot see the
   phone's screen, the other end of a text, or the sound of a ringing
   phone.
