# .wt.sh

.wt.sh runs the services of a checkout. Its rules:

- put it in the main checkout and list it in .git/info/exclude
- wt_prepare runs once in wt new (never in the main checkout)
- wt_start and wt_stop start and stop the servers, in a worktree and in the main checkout alike
- wt_cleanup removes what wt_prepare made outside the folder, before wt rm removes the worktree
- a missing function is skipped
- wt and hc-bg are found even when their folder is not on PATH
- each function runs at the top of the checkout with sh -e; a failure stops wt and shows the last 5 log lines
- their output goes to wt.log in the checkout's git folder, not the screen
- wt info key=value adds to the JSON of wt new, wt start and wt ls
- show each port you use as localhost:<port> in wt info (wt ls checks them, wt free-port skips them)
- name values that several functions use at the top of the file
- name values that only one function uses inside it, taking them with $(...)
- write commands from top to bottom, with no branches or arithmetic (an until-sleep wait is fine)

## Called from .wt.sh

- wt copy-from-main <path>...  copy from the main checkout to here (missing ones are skipped)
- wt info <key>=<value>...     add to the JSON (branch, path, main, wt_log, state and down are taken)
- wt main                      print the folder of the main checkout
- wt name                      print the name for URLs and terminals: main, else lowercase letters, digits and -, at most 24
- wt free-port <port>          print the first port from <port> up that nothing listens on and no other
                               checkout shows as localhost:<port> in its info
