# -*- cperl -*-

use ExtUtils::testlib;
use Test::More;
use Test::Differences;
use Config::Model::Role::Utils;

use warnings;
use strict;
use lib "t/lib";

subtest "split string" => sub {
    my @tests = (
        [ q!warp std_id:toto DX!, qw/warp std_id:toto DX/],
        ["olist2:.select(aa2 = foo) ab2", "olist2:.select(aa2 = foo)","ab2"],
    );

    foreach my $subtest (@tests) {
        my ( $str, @command ) = @$subtest;
        push @command, $str unless @command;
        my @res = Config::Model::Role::Utils::_split_string($str);
        my $label = length $str > 20 ? substr($str,0,20).'...' : $str;

        eq_or_diff( \@res, \@command, "test _split_string with '$label'" );
    }
};

done_testing;
