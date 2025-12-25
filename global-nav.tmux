#!/usr/bin/env bash

is_vim="ps -o state= -o comm= -t '#{pane_tty}' | grep -iqE '^[^TXZ ]+ +(\\S+\\/)?g?(view|n?vim?x?)(diff)?$'"

tmux bind-key -n C-h if-shell "$is_vim" "send-keys C-h" "if-shell '[ #{pane_at_left} -eq 1 ]' 'run-shell \"~/.local/bin/global-nav west\"' 'select-pane -L'"
tmux bind-key -n C-j if-shell "$is_vim" "send-keys C-j" "if-shell '[ #{pane_at_bottom} -eq 1 ]' 'run-shell \"~/.local/bin/global-nav south\"' 'select-pane -D'"
tmux bind-key -n C-k if-shell "$is_vim" "send-keys C-k" "if-shell '[ #{pane_at_top} -eq 1 ]' 'run-shell \"~/.local/bin/global-nav north\"' 'select-pane -U'"
tmux bind-key -n C-l if-shell "$is_vim" "send-keys C-l" "if-shell '[ #{pane_at_right} -eq 1 ]' 'run-shell \"~/.local/bin/global-nav east\"' 'select-pane -R'"
