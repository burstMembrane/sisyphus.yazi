PLUGIN_DIR := ~/.config/yazi/plugins/sisyphus.yazi
LOG_FILE := ~/.local/state/yazi/yazi.log

.PHONY: dev tail link unlink

# Run yazi with debug logging (restart manually after changes - no hot-reload)
dev:
	YAZI_LOG=debug SISYPHUS_DEST=/Volumes/VIDEO yazi 

# Tail the yazi log file (filtered for sisyphus)
tail:
	tail -f $(LOG_FILE) | grep --line-buffered -i sisyphus

# Tail all yazi logs (unfiltered)
tail-all:
	tail -f $(LOG_FILE)

# Symlink plugin to yazi plugins directory (replaces any existing install)
link:
	rm -rf $(PLUGIN_DIR)
	ln -s $(CURDIR) $(PLUGIN_DIR)

# Remove plugin symlink
unlink:
	rm -f $(PLUGIN_DIR)
