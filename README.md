# Mail Bank

A World of Warcraft addon for WoW Forever that turns your mailboxes into a searchable bank. See the items in every character's mail in one list, and withdraw what you need in a click or two.

## Use

Open a mailbox and click the **Mail Bank** tab, next to Inbox and Send Mail. Visit a mailbox once on each character; their items are remembered from then on.

- **Search** by name, type, slot or quality. Words can be combined, such as `cloth` or `rare sword`.
- **Filter** by character, and click a column header to sort.
- **Click** an item to take one stack. **Right-click** to take every stack in this mailbox.
- **Withdraw results** takes everything in this mailbox that matches your search.
- **Hover** over an item to see which characters have it and when it expires.

Stacks closest to expiring are taken first. C.O.D. and Game Master mail is listed but never taken.

Away from a mailbox, `/mailbank` or `/mb` opens the list in its own window.

| Command | What it does |
|---|---|
| `/mailbank` | Open or close Mail Bank |
| `/mailbank reset` | Put the window back in the middle of the screen |
| `/mailbank forget <name>` | Remove a character you no longer play |
| `/mailbank debug <item>` | Show what the game reports for an item, for bug reports |

## Mail expires

Mail is not permanent storage. In the game's standard rules, expired mail returns to its sender once, and is deleted the second time. Mail Bank shows the time left on every item and warns you at login about mail within 3 days of either.

## Limits

- The game loads at most 100 mails per mailbox. Mail Bank shows how many more are waiting; they load as you empty it.
- You can only withdraw from the mailbox of the character you are playing.
- Characters on different WoW accounts don't share a list.
- Mail you send to your own characters is listed right away, with an estimated expiry until that character opens a mailbox.

## Install

Download this repository and put its files in a folder named `MailBank` inside `World of Warcraft\_forever_\Interface\AddOns`, then restart the game.
