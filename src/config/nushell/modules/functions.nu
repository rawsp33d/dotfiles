##
## SHORTCUTS
##

export def l [dir: glob = "."] {
	ls -la $dir | if ($in | is-empty) {} else { select name type size target mode user group modified }
}

##
## UTILS
##

# Run closure as root
export def nudo [
	fn: closure # The closure to run
] {
	sudo nu --stdin -c $"do (view source $fn)"
}

# Return whether the input is the given type
export def is [
	type: string
]: any -> bool {
	describe --detailed | $in.type == $type
}

# Duplicate files to another location.
# Places them in the same folders relative to destination.
export def dupe [
	direction: string # whether to dupe `to` or `from` the $path
	path: path # the path to dupe to/from
	...files: path # files to dupe
] {
	if $direction == "to" {
		^cp -r ...$files $path
	} else {
		for file in $files {
			cp -r $"($path)/($file)" $file
		}
	}
	# TODO: mv (d cu down | ls -s $in | get name | to text | fzf -m | str trim | prepend (d cu down) | path  join) .
}

# Paste from clipboard
export def put [
	--no-newline (-n) # trim newline
	--selection (-s) # use selection clipboard
] {
	# TODO: do more concisely
	if $selection {
		wl-paste --primary | if $no_newline { str trim } else {}
	} else {
		wl-paste | if $no_newline { str trim } else {}
	}
}

# type last arg from previous command
export def last-arg [] {
	let cmd = (history | last)
	$cmd | split row (char space) | last
}

# Print input and pass it on
export def spy [
	value?: any # override the value to print
] {
	do {|input|
		if ($value | is-empty) { $input } else { $value }
		| print $in
		$input
	} $in
}


# Render template using `tera-cli`
export def rend [
	template: string
]: [
	string -> string
	record -> string
] {
	let temp_file = ^mktemp -t rend.XXX.tmp
	$template | save -f $temp_file
	let res = $in
	| if ($in | is string) { from nuon } else {}
	| to json --raw
	| tera --stdin --template $temp_file
	rm $temp_file
	$res
}

##
## APPS
##

# fzf through files, typing result.
# Requires: `fd`
export def fzf-files [] {
	fd --type f --hidden | fzf --prompt "FILES> "
}

# fzf through directories, navigating to result
# Requires: `fd`
export def --env fzf-cd [] {
	cd (fd --type d --hidden | fzf --prompt "FOLDERS> " | str trim)
}

# fzf through shell history, typing result.
export def fzf-history [
	--query (-q): string # Optionally start with given query.
] {
	history | get command | reverse | to text | fzf --prompt "HISTORY> " --query $"($query)"
}

export def zoxide-nodes [] {
	let result = zoxide query --list | lines | each {
		split row / | last
	}

	{
		options: {
			completion_algorithm: substring
			sort: false
		}
		completions: $result
	}
}

# Open tabs and panes in my usual layout.
#
# TODO: support a project file that can override the default layout
@deprecated "Use tig in neovim instead."
@category deprecated
export def --env pj [
	query?: string@zoxide-nodes
] {
	if not ($query | is-empty) {
		cd (zoxide query $query)
	}
	wezterm cli spawn --cwd . -- nu -e nvim
	wezterm cli spawn --cwd . -- nu -e tigs
	wezterm cli spawn --cwd . -- nu
	wezterm cli activate-tab --tab-index 0
	wezterm cli kill-pane
}

# Attach to existing session, or create new.
# If inside a session already, rename it.
export def ta [
	name?: string # Optional name. Defaults to name of current directory.
] {
	let name = if ($name | is-empty) { pwd | basename $in } else { $name }
	let isTmux = "TMUX" in ($env | transpose keys | get keys)
	if $isTmux {
		tmux rename-session $name
		echo "Renaming session to: $name"
	} else {
		tmux -u new-session -A -s $name
	}
}

# Attach to existing session using fzf'd list
export def tj [
	name?: string # Optional name. Defaults to name of current directory.
] {
	let name = if ($name | is-empty) { tmux list-sessions -F '#{session_name}' | fzf } else { $name }
	ta $name
}

# Get ip
export def wimi [
	--local (-l)
]: nothing -> string {
	if $local {
		return (
			ip --json addr
			| from json
			| where link_type == ether and addr_info.local != []
			| get addr_info
			| flatten
			| where family == inet
			| get local
			| first
		)
	}
	http get https://ipv4.icanhazip.com
}

# Hotwire system library symlink.
export def hotwire [
	name: string # Name of the library
	version: string # Target version suffix
] {
	$"/usr/lib/lib($name).so"
	| sudo ln -sr $in $"($in).($version)"
}

def path_segments [] {
	pwd | split row (char path_sep) | skip
}

# Replace a substring in your path.
#
# Taken from zsh's `cd foo bar`
export def --env rd [
	from: string@path_segments
	to: string
] {
	pwd | str replace $from $to | cd $in
}

# Zoxide in a subdir.
# TODO
export def --env --wrapped Z [...rest: string] {
}

# Ergonomic wrapper for `sd`.
#
# Uses `rg` to get applicable list of files.
# If no replacement is given, just runs `rg` to search.
export def sdd [
	pattern: string # Pattern to search for
	replace?: string # Replacement string
] {
	if ($replace | is-empty) {
		rg $pattern
		return
	}
	sd $pattern $replace ...(rg -l $pattern | lines)
}

# Browse patches in a dir. Keys are listed at the bottom of the TUI.
export def patches [dir: path = .tmp/patches] {
	# keyed by basename, plus the last cursor row under `cursor`
	let state = $dir | path join .patches.nuon
	let load = {|| if ($state | path exists) { open $state } else { {} } }
	let rows = {||
		let marks = do $load
		mkdir $dir

		let patches = ls $dir | where type == file and name =~ '\.(patch|diff)$' | sort-by name
		let width = $patches.name | path basename | str length | append 0 | math max
		$patches | each {|p|
			let file = $p.name | path basename
			let mark = $marks | get -o $file
			let applied = if $mark.at? == $p.modified { $mark.applied } else {
				git apply --check --reverse $p.name | complete | $in.exit_code == 0
			}
			$p | merge {
				file: $file
				# tui table splits columns evenly, so fold them into one padded column
				patch: $"(if $applied { '✓' } else { ' ' }) ($file | fill -w $width)  ($p.modified | date humanize)"
				applied: $applied
				head: (open --raw $p.name | lines | take while { $in !~ '^diff ' } | str replace 'Subject: ' '' | str join "\n")
			}
		}
	}
	let mark = {|row, applied|
		do $load | upsert $row.file {at: $row.modified, applied: $applied} | save -f $state
		do $rows
	}
	# tui has no way to move the cursor from code, so press keys through Rex when we're in it
	let press = {|...keys| if 'REX_BLOCK' in $env { rex send-key -b $env.REX_BLOCK ...$keys o+e> /dev/null } }
	let apply = {|row, ...flags|
		let result = git apply ...$flags $row.name | complete
		if $result.exit_code != 0 { error make {msg: ($result.stderr | lines | first)} }
		do $mark $row ('--reverse' not-in $flags)
	}
	# tty keys need the terminal (editor, pinentry, pager), so they exit the TUI, run, then reopen it
	let keys = [[key desc tty run];
		[enter apply false $apply]
		[alt+enter stage false {|row| do $apply $row '--index' }]
		[v revert false {|row| try { do $apply $row '--reverse' '--index' } catch { do $apply $row '--reverse' } }]
		[t toggle false {|row| do $mark $row (not $row.applied) }]
		[shift+t toggle+next false {|row| let data = do $mark $row (not $row.applied); do $press down; $data }]
		[y copy false {|row| $row.head | lines | first | wl-copy o+e> /dev/null }]
		[p path false {|row| $row.name | wl-copy o+e> /dev/null }]
		[r refresh false {|_| do $rows }]
		[g top false {|_| do $press home }]
		[shift+g bottom false {|_| do $press end }]

		[m msg true {|row| $row.head | ^less -R }]
		[d diff true {|row| open --raw $row.name | if (which delta | is-empty) { ^less -R } else { ^delta } }]
		[e edit true {|row| ^$env.EDITOR $row.name }]
		[c commit true {|row|
			let body = mktemp -t
			let subject = open --raw $row.name | git mailinfo $body /dev/null | lines | parse 'Subject: {s}' | get 0.s
			let msg = [$subject (open --raw $body)] | str join "\n\n" | str trim
			rm $body
			git commit -S --edit -m $msg
		}]

		# actions with side effects
		[shift+a am true {|row| git am -S --committer-date-is-author-date $row.name; do $mark $row true | ignore }]
		[x todo false {|row|
			# tasks the patch lists, as lines with any bullet or checkbox stripped
			let done = $row.head | lines | str replace -r '^\s*[-*] (\[.\] )?' ''
			open --raw TODO.md | lines | each {|line|
				let task = $line | str replace -r '^\s*[-*] \[ \] ' ''
				if $task != $line and $task in $done { $line | str replace '[ ]' '[x]' } else { $line }
			} | to text | collect | save -f TODO.md
		}]
		[shift+d delete false {|row| trashy put $row.name; do $load | reject -o $row.file | save -f $state; do $rows }]
		[shift+f forget false {|_| do $load | select -o cursor | save -f $state; do $rows }]
	]
	let help = $keys | each { $"($in.key) ($in.desc)" } | str join '  '
	loop {
		let data = do $rows
		let cursor = $data.file | enumerate | where item == (do $load | get -o cursor) | get -o 0.index | default 0
		if $cursor > 0 { job spawn { sleep 100ms; do $press ...(1..$cursor | each { 'down' }) } | ignore }
		let ui = $data | tui split --vertical --sizes [70% 1fr 2] [
			(tui split [
				(tui table --id list --columns [patch] --on-select {|state| $"(ansi title)($state.selected.file)(ansi st)" | save --raw --append /dev/tty })
				(tui preview --title files {|row| COLUMNS=$env.TUI_WIDTH git apply --stat $row.name | str replace -ar '(?m)(\| +\d+ )(\+*)(-*)$' $"${1}(ansi green)${2}(ansi red)${3}(ansi reset)" })
			])
			# a label has no border, so wrapped text copies without a margin
			(tui label {|row| $row.head | fold -s -w $env.TUI_WIDTH })
			(tui label {|_| $help | fold -s -w $env.TUI_WIDTH | lines | str trim | str join "\n" })
		]
		let result = $keys
		| reduce -f $ui {|k, ui| $ui | tui bind $k.key {|state| if $k.tty { {action: submit, selected: {run: $k.run, row: $state.selected}} } else { do $k.run $state.selected } } }
		| tui run --refresh 2min $rows
		do $load | upsert cursor $result.values.list.row?.file? | save -f $state
		if $result.action != submit or $result.selected.row == null { break }
		do $result.selected.run $result.selected.row
	}
}
