# The live phone test

The tests that only a real phone can settle. Run them in one session, with
the phone on the same network as the Mac, and KDE Connect switched on.

Every line is a test with a pass and a fail. Write down what happened, and
put the result in the story it belongs to in `STORIES.md`.

## Before the session

- The phone is on the same network as the Mac, and the Mac is on WiFi.
- KDE Connect on the phone is on, and the phone shows the Mac as paired.
- The app is the signed build: `build.sh` signs with an Apple Development
  certificate when there is one, and the app says so under Settings > Build.
  An ad-hoc build cannot deliver to Notification Center, and macOS refuses
  it with `UNErrorDomain` code 1.
- The phone's Telephony plugin is on, with the **Phone** and **Call log**
  permissions. Without them the plugin never starts and no telephony packet
  is ever sent, although the phone still advertises the packet types.
- The phone's Contacts permission is on, and the phone has been told, per
  device, that it may send its contacts to this Mac.

The Mac's own address is 192.168.0.0/16 on the home network; the phone and
the Mac have to be on the same subnet for discovery to work.

During the session, start the app with `--session-check`. It runs the way it
always does and writes down what the app can see about itself and the phone:
the kind of signature the build carries, what macOS allows the app to show,
where the menu bar icon sits, and for every text the Mac sent, how many times
it went on the wire and how many copies the phone holds. The report is at
`~/Library/Application Support/CKonnekt/Session/session-check.json`, and it
holds no message text.

## The tests

### T-01 The link comes back on its own (S-004)

1. The phone is paired and the Dashboard says **Connected**.
2. Take the phone out of WiFi range, or turn its WiFi off.
3. Wait until the Dashboard says **Offline**.
4. Turn the WiFi back on.
5. The Dashboard must say **Connected** again, with no action on the Mac.

**Pass:** the card goes Offline and back to Connected by itself.
**Fail:** the card stays Offline until **Reconnect** is pressed.

### T-02 The Mac survives a restart (S-004)

1. Quit CKonnekt with Command-Q.
2. Open it again from the Dock.
3. The phone must be found and paired again, with no key to compare.

**Pass:** the phone comes back on its own.
**Fail:** the phone has to be paired from scratch.

### T-03 An alert arrives (S-009, S-010)

1. Send yourself a message on the phone, or have someone send one.
2. The alert must appear in Notification Center within a second, with the
   app's name as the subtitle and the body as the text.
3. Reply from the Notification Center. The reply must arrive on the phone.

**Pass:** the alert shows and the reply lands.
**Fail:** the alert does not show, or the reply does not arrive.

### T-04 A secret stays hidden (S-009)

1. A one-time code arrives in an alert on the phone.
2. The code must be shown as the phone sent it, in Notification Center and in
   the app's own list. The phone decides what to hide: Android keeps a code
   out of sight while the phone is locked, and the stock desktop client shows
   the text as it was received.
3. With **Hide codes and passwords** turned on in Settings, the code must be
   shown as dots, in Notification Center and in the app's own list.
4. One alert at a time can be shown in full, and the code can still be
   copied.

**Pass:** the code shows as sent with the switch off, as dots with it on,
and it can be copied either way.
**Fail:** the code is hidden when the switch is off, or it cannot be copied.

**Note:** the phone must be unlocked for the code to arrive at all. A locked
phone sends the system's own wording, "Sensitive notification content
hidden", and there is no code in the alert to hide.

**Note:** Android hides the text of a sensitive notification from every app
that listens for notifications, the stock desktop client included. The phone's
messaging app marks its alerts that way, so the Mac gets the redacted wording
even when the phone is unlocked. Use an alert from an app that does not hide
its content to test the Mac's own masking.

### T-05 A notification is dismissed on both sides (S-011)

1. An alert arrives on the phone.
2. Dismiss it on the Mac.
3. The alert must be gone from the phone's shade.

**Pass:** the alert is gone from the phone's shade, and the Mac's copy is
gone from Notification Center too.
**Fail:** the alert is still in the phone's shade, or the Mac's copy stays in
Notification Center.

### T-06 The alert's own buttons (S-012)

1. An alert arrives from an app that has buttons, such as a chat app with a
   "Reply" action.
2. The buttons must show in Notification Center.
3. Pressing one must do what it says on the phone.

**Pass:** the buttons show in Notification Center, and pressing one does what
it says on the phone.
**Fail:** the buttons do not show, pressing one does nothing, or the phone
does not show the result of the press.

### T-07 A text goes out and comes back (S-008)

**This one reaches the phone. Ask before it is sent.**

1. Write a text in a conversation and send it.
2. The bubble must say **Sent from Mac** at once.
3. The phone must receive it within a few seconds.
4. When the phone's provider reports the text, the bubble must say
   **Android reported sent**.

**Pass:** the bubble changes to **Android reported sent** and the phone has
the text.
**Fail:** the bubble stays **Sent from Mac**, or the phone never gets it.

**Note:** send the text to another number, not to the phone's own number. A
text that arrives over the network is an incoming message on the phone, so
the phone's own copy of it can never confirm the bubble. A text sent to
somebody else is the case that shows **Android reported sent**.

### T-08 A text that never leaves (S-008)

**This one reaches the phone. Ask before it is sent.**

**Note:** send the text to another number, not to the phone's own number. A
text that arrives over the network is an incoming message on the phone, so
the phone's own copy of it can never confirm the bubble.

1. Turn the phone's WiFi off.
2. Wait until the Mac knows the phone is gone — the device card says
   **Offline**. The link notices a phone that vanishes in about a minute, and
   a text sent before that goes into a socket that is going nowhere. The
   stock desktop client has no queue at all and loses such a text too.
3. Send a text from the Mac.
4. The bubble must wait for the phone. It says **Waiting for the phone** at
   once, and **Do not send** is offered.
5. Turn the WiFi back on.
6. The Mac must reach the phone. The phone's address has usually changed, so
   this is the step that finds the phone by the name it announces.
7. The bubble must go out by itself, exactly once, and end as **Android
   reported sent** when the phone's provider reports the text.

**Pass:** the text waits, goes out when the phone is back, is confirmed, and
the phone has it once.
**Fail:** the text is lost, or it goes out twice.

### T-09 A file goes to the phone (S-014)

**This one reaches the phone. Ask before it is sent.**

1. Drop a file on the menu bar icon, or send one from the Files page.
2. The transfer must show progress and then finish.
3. The phone must have the file, in the place the app says it went.

**Pass:** the transfer shows progress and finishes, and the file is on the
phone in the place the app says.
**Fail:** the transfer stops short, or the file is not there.

### T-10 A file comes from the phone (S-015)

1. Send a file to the Mac from the phone's KDE Connect share menu.
2. The Mac must show it on the Files page, and it must open.

**Pass:** the file shows on the Files page with its name and its size, and it
opens with the contents it had on the phone.
**Fail:** nothing shows, or the file opens empty, or as another file.

### T-11 The clipboard goes both ways (S-017, S-018, S-019)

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

### T-12 The phone is located (S-020)

1. Press **Locate** on the device card.
2. The phone must ring.
3. The button must say **Locating** while it does.
4. The phone must show a banner titled **Found it**. Swiping that banner away
   must stop the sound.

**Pass:** the phone rings, the button says **Locating** while it does, the
banner titled **Found it** shows, and swiping the banner away stops the
sound.
**Fail:** the phone does not ring, the button does not say **Locating**, the
banner does not show, or the sound cannot be stopped.

### T-13 The ringer is muted (R-002)

**This one reaches the phone. Ask before it is sent.**

1. On the Calls page, press **Mute Ringer**.
2. The phone's ringer must go quiet, and the button must say it is muted.

**Pass:** the phone's ringer goes quiet and the button says it is muted.
**Fail:** the phone keeps ringing, or the button does not say it is muted.

### T-14 The phone's files (S-021)

1. Open **Phone Files**.
2. The places must list the phone's storage.
3. A folder must open, and a file must be pulled to the Mac.

**Pass:** the places list the phone's storage, a folder opens, and a file is
pulled to the Mac with the contents it had on the phone.
**Fail:** the list is empty, a folder does not open, or the file arrives
empty, or as another file.

### T-15 The phone's contacts (S-022)

1. Open **Contacts**.
2. The phone's contacts must be there, a thousand of them if the phone has
   that many.
3. A search for a surname must find the Mac user's own contact first, when
   the phone has two people with that surname.

**Pass:** the contacts are there, a search for a surname finds them, and the
Mac user's own contact comes first when the phone has two people with that
surname.
**Fail:** the list is empty, a search finds nothing, or the wrong contact
comes first.

### T-16 The calls that came in (S-023, S-027)

1. Call the phone from another phone, and let it ring twice.
2. The Mac must show a ringing call, and then a missed call.
3. The Calls page must list it, with the name or the number.

**Pass:** the Mac shows the ringing call and then the missed call, and the
Calls page lists it with the name or the number.
**Fail:** nothing shows on the Mac, or the call is missing from the page.

### T-17 The pointer and the keyboard (R-001)

**The Mac asks for the Accessibility permission. Give it.**

1. From the phone's KDE Connect remote control, move the pointer.
2. The pointer on the Mac must move with it, relative and absolute.
3. Click, double-click, right-click, drag and scroll must all work.
4. Type on the phone's keyboard. The text must appear in the focused Mac
   application, with the modifiers right.

**Pass:** the pointer moves both ways, every action works, and the typed text
lands in the focused Mac application with the modifiers right.
**Fail:** the pointer does not move, one of the actions does nothing, or the
text lands in the wrong place, or with the wrong modifiers.

### T-18 Presenter and media keys (R-001)

1. The presentation pointer must follow the phone, stay above other windows
   without taking the focus, and go away when the phone stops it.
2. The presenter buttons for previous, next, fullscreen, escape and zoom
   must work.
3. Play, pause, play/pause, next and previous must control whatever is
   playing on the Mac.

**Pass:** the pointer follows the phone, stays above other windows without
taking the focus, and goes away when the phone stops it, and every button and
key does what it says.
**Fail:** the pointer does not follow, takes the focus, or stays after the
phone stops it, or a button or a key does nothing.

### T-19 The app starts at login (S-024)

1. Turn on **Start at login** in Settings > General.
2. Log out and back in.
3. The app must be running without being opened by hand.

**Pass:** the app is there after the login.
**Fail:** it has to be opened by hand.

### T-20 The menu bar and the window (S-026)

1. Open CKonnekt from the menu bar. The window must come forward and take
   the focus.
2. Close the window. The app must stay in the menu bar, with no Dock icon.
3. Open it again from the menu bar. The Dock icon must come back.

**Pass:** the window comes forward and takes the focus, closing it leaves the
app in the menu bar with no Dock icon, and opening it again brings the Dock
icon back.
**Fail:** the window does not come forward, the app leaves the menu bar or
keeps its Dock icon, or the Dock icon does not come back.

### T-21 A ping reaches the other side (S-030)

**The Mac's ping reaches the phone. Ask before it is sent.**

1. On the phone, open KDE Connect and use its **Send ping** action.
2. The Mac must show a notification with the name of the phone as the title
   and **Ping!** as the text.
3. On the Mac, choose **Device ▸ Ping** — the command names the phone it
   pings, so it is clear which one was pinged.
4. The phone must show its own ping notification.

**Pass:** the ping shows on the other side, both ways.
**Fail:** nothing shows, or the Mac says it pinged and the phone heard
nothing.

### T-22 The phone is called again by hand (S-004)

1. The phone is paired and the Dashboard says **Offline**.
2. Press **Reconnect** on the device card, or in the Device menu.
3. The phone must be found and connected, even when its address is not the
   one the Mac had before.

**Pass:** the card goes back to **Connected**.
**Fail:** the card stays **Offline**, or the Mac only tries the address the
phone has left.

## After the session

- Every test that passed goes into the story it belongs to, and the story
  loses its *except the test with the real phone*.
- Every test that failed becomes a bug, not a note. A failed test in this
  list is the one thing that keeps 1.0 from happening.
