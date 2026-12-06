# Review: the payout key's Keychain calls off the main actor

Branch `fix/bittensor-keychain-off-main-1206`, for the owner's review. Not
merged: it changes wallet and payout code (BTEASY.md), and some of its timing
is visible in the payout key's screens and in the sign out and account
deletion confirmations.

## Why

A Keychain call is an xpc round trip to securityd, which can block for
seconds: securityd busy, a read before the first unlock, the macOS login
keychain locked or being repaired. On the main actor it freezes the app, the
same way as the launch hang (factury crash/ios ROOT-CAUSES I2). The tunnel's
Keychain calls left the main actor on main (d3670182, merge of
`fix/keychain-off-main-1206`). The payout key's store
(BittensorLocalKeyStore) was the one Keychain user left, and the app called it
on the main actor:

- each sign out (the account menu and the main screen,
  BittensorKeySignOut.request): two Keychain reads, through the sdk flow
  needsBackup makes;
- the delete account confirmation, its four warning parts, each a
  needsBackup in a SwiftUI body, so on every render (SettingsView, iOS and
  macOS);
- the sessions screen's sign out message, a needsBackup in its body;
- the account deletion's forgetNetwork (a delete and two reads);
- the Earnings card and Key screen: the sdk flow reads the store on its
  caller's thread as it is made (each Earnings visit), and for a reload,
  the Key screen's opening, a reveal and the start of a keep or delete
  confirmation. The sdk already runs its set up, finish, retry, submit and
  close on goroutines.

## What changes

- BittensorLocalKeyStore has a serial queue of its own
  (`BittensorLocalKeyStore.queue`). Every app call into the store runs there.
- Sign out: the request reads the store on the queue, then signs out or
  shows the warning on the main actor. A second tap while the read is out is
  the same tap and is ignored.
- Delete account: the confirmation opens once the read says whether the key
  is saved (`confirmDeleteAccount`); its four parts show what that read found
  (`deleteAccountKeyNeedsBackup`).
- Sessions: the warning reads the store as the screen shows and again as a
  confirmation opens (`readKeyNeedsBackup`); the message shows the last
  answer.
- Account deletion: forgetNetwork is queued on the store's queue right before
  the sign out starts, in the same order as before, without waiting for it.
- The Earnings seam (`SdkBittensorKeyFlow`) makes the sdk flow, and makes
  every call that changes it, on the store's queue, in the order the app makes
  them. That order matters: a reveal moved to a queue alone could be
  overtaken by a hide made after it on the main actor (leaving the
  foreground), and show the words again; with every call on one queue, a hide
  always runs after the reveal before it. The flow publishes each change
  (`bittensorLocalKeyFlowChanged`) and the model refreshes then, as it already
  did for the goroutine work. The reads (card, screen, words, copy, word
  check, reminder, disclaimers) answer at once from the flow's state, with no
  Keychain call. The reminder's notes (preferences, not the Keychain) are
  written at once, as before.
- BittensorKeyModel and its 26 unit tests are unchanged: the model still
  calls the seam synchronously, and its stand-in flow answers at once.

## What a user can notice

All of these are normally a few milliseconds; they grow only while securityd
is slow, which is when the app used to freeze instead.

1. A sign out tap signs out, or shows the key warning, once the store's read
   lands. While securityd is slow the tap seems to do nothing for that time.
2. Delete account opens its confirmation once the read lands, never without
   its warning when one applies.
3. The sessions screen's sign out message shows the read made as the screen
   appeared, then the one made as the confirmation opened. If the key was
   saved or deleted in between (only on another screen), the message can show
   the earlier answer until the later read lands.
4. The Earnings card shows its loading state until the flow is made.
5. On the Key screen each change shows when the flow publishes it, one hop
   later than before: the words after a reveal, the confirmation after Keep
   or Delete, the screen closing when it is done.
6. Until the flow is made, `fundsDisclaimer(at:)` answers none, as it did
   when no flow could be made. The claim and change-wallet sheets that read
   it open on a tap, after the flow exists.

## Tests

On this branch, and against main d3670182 (without this change):

| test | branch | main d3670182 |
|---|---|---|
| test-main-actor-keychain_test.go TestNoPayoutKeyStoreCallOnTheMainActor (source contract: every app call into the store, and the seam's flow construction and store-reading calls, run on the store's queue) | passes | fails: 13 main-actor sites (SettingsView x4 and forgetNetwork, SessionsView, BittensorKeySignOut.request, the seam's construction, reload, openScreen, reveal, confirmKeep, confirmDelete) and no runner on the queue |
| test-bittensor-seam_test.go (swiftc: the production seam and store over a synthetic sdk flow and an in-memory keychain behind BittensorKeychain; a gate holds securityd until a later main queue turn) | main-actor 8 checks, order 6 checks | fails: the store has no queue. With the seam's calls made synchronously instead, the main-actor scenario fails 5 checks ("a keychain call waited on the main thread for securityd") |
| test-bittensor-local-key_test.go TestBittensorKeySignOutAndAccountDeletion (updated to the new shapes; same intent: every warning still shows, and the key is forgotten before the sign out) | passes | this version fails 3 checks: the sessions message reads the store inline, the four parts each read it, and the confirmation opens before any read |

test-bittensor-local-key_test.go's TestBittensorKeyCardLeadsAndBackUpFirstOpensTheKey
fails on main and here alike ("the reminder's tap lost completionHandler([])");
this branch does not touch it.

XCTests updated, typechecked against this branch's app module (macOS), not
run (no Xcode runs here):

- BittensorKeyModelTests.aSignOutWarnsOnlyWhileAKeyIsUnsaved: async, waits
  for the store's queue, and also checks that a second tap is ignored and
  that the read runs off the main thread.
- BittensorKeyFlowIntegrationTests: waits for the store's queue after each
  seam call whose result it reads (`settled()`, 18 places).

The whole app typechecks against the current sdk's headers for iOS 16,
macOS 13.5, the direct download build and iOS DEBUG, with the same warnings
as main. Not built in Xcode, not run on a device.

Run:

    GOWORK=off go test -count=1 test-main-actor-keychain_test.go test-bittensor-seam_test.go test-bittensor-local-key_test.go

## Not in this branch

- The sdk flow still reads the store on its caller's thread for these calls;
  the app now makes them off the main actor. Making those reads asynchronous
  in the sdk, as SetUpPayouts already is, would cover the other apps that
  embed the flow too.
- Android's payout key store was not examined.

## To merge

The branch is based on 5522d350, the tunnel fix, which main has
(d3670182). Once approved: `git merge --no-ff fix/bittensor-keychain-off-main-1206`,
then run the tests above on the merged tree, and the XCTests in Xcode.
