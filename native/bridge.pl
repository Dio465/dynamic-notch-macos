#!/usr/bin/perl
# Copyright (c) 2026 Dio465. MIT License.
#
# Loads MediaBridge into this perl process. /usr/bin/perl is an Apple platform
# binary, so it can still open the private MediaRemote framework on macOS
# versions that refuse the same load from a third-party app.
# The library's constructor reads DN_COMMAND and does the work.

use strict;
use warnings;

$| = 1;

my $dylib = $ARGV[0] // "";
if ($dylib eq "" || !-e $dylib) {
    print STDERR "dynamic-notch: bridge library not found\n";
    exit 1;
}

my $handle = DynaLoader::dl_load_file($dylib, 0);
if (!$handle) {
    my $error = DynaLoader::dl_error();
    print STDERR "dynamic-notch: failed to load bridge: " . ($error // "unknown error") . "\n";
    exit 1;
}

# The constructor handles the command and either exits or runs a loop.
print STDERR "dynamic-notch: bridge loaded but did not handle DN_COMMAND\n";
exit 1;
