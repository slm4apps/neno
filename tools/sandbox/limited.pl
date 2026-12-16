#!/usr/bin/perl
# limited.pl SECONDS cmd args...: run the command in its own process group; kill the whole group
# when the time is up or when this script is killed. Exit 124 on timeout.
use strict;
my $secs = shift @ARGV;
my $pid = fork();
die "fork: $!" unless defined $pid;
if (!$pid) { setpgrp(0, 0); exec @ARGV or exit 127; }
sub killgrp { kill 'KILL', -$pid; kill 'KILL', $pid; }
$SIG{TERM} = $SIG{INT} = $SIG{HUP} = sub { killgrp(); waitpid($pid, 0); exit 143; };
$SIG{ALRM} = sub { killgrp(); waitpid($pid, 0); print STDERR "neno-sandbox: timeout after ${secs}s, process group killed\n"; exit 124; };
alarm $secs;
waitpid($pid, 0);
my $status = $? >> 8;
alarm 0;
killgrp();    # nothing may outlive the main process
exit($status);
