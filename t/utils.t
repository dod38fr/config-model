use ExtUtils::testlib;
use Test::More;
use Test::Differences;

use Config::Model::StringUtils qw/split_string select_re/;

use warnings;
use strict;
use lib "t/lib";

subtest "split string" => sub {
    my @tests = (
        [ qq!#"root comment " std_id:ab X=Bv -\na_string="titi and\nfoo"!, '#"root comment "', 'std_id:ab', 'X=Bv', '-', qq!a_string="titi and\nfoo"!],
        [ q!std_id:~"/a\".*/"!, ],
        [ q!std_id:~"a\".*"!, ],
        [ q!a:~/b.*/.="\"a"! ],
        [ q!a:~"b.*".="\"a"! ],
        [ q!m:=a,"a b "! ],
        [ q!a:=~"s/.*\".*/c/g"! ],
        [ qq!#'root comment ' std_id:ab X=Bv -\na_string='titi and\nfoo'!, q!#'root comment '!, 'std_id:ab', 'X=Bv', '-', qq!a_string='titi and\nfoo'!],
        [ q!std_id:~'/a\'.*/'!, ],
        [ q!std_id:~'a\'.*'!, ],
        [ q!a:~/b.*/.='\'a'! ],
        [ q!a:~'b.*'.='\'a'! ],
        [ q!m:=a,'a b '! ],
        [ q!a:=~'s/.*\'.*/c/g'! ],
        [ q!a_string="titi and\nfoo"!],
        [ q!'a_string'='titi and\nfoo'!],
        [ q!"a_string"="titi and\nfoo"!],
        [ q!"a.string"=foo!],
        [ q!warp std_id:toto DX!, qw/warp std_id:toto DX/],
        ["olist2:.select(aa2 = foo) ab2", "olist2:.select(aa2 = foo)","ab2"],
    );

    foreach my $subtest (@tests) {
        my ( $str, @command ) = @$subtest;
        push @command, $str unless @command;
        my @res = split_string($str);
        my $label = length $str > 20 ? substr($str,0,20).'...' : $str;

        eq_or_diff( \@res, \@command, "test _split_string with '$label'" );
    }
};

subtest "select regexp" => sub {
    my @tests = (
        [ q{(Files:0 eq "foo.c")},         'Files:0',    'eq', '"foo.c"' ],
        [ q{(foo eq 'bar baz')},           'foo',        'eq', "'bar baz'" ],
        [ q{("foo bar" eq "baz")},         '"foo bar"',  'eq', '"baz"' ],
        [ q{(foo:bar ne 'baz')},           'foo:bar',    'ne', "'baz'" ],
    );

    foreach my $test (@tests) {
        my ( $arg, $path, $op, $value ) = @$test;
        my ( $got_path, $got_op, $got_value ) = $arg =~ select_re();
        eq_or_diff( [ $got_path, $got_op, $got_value ],
            [ $path, $op, $value ], "select regexp with '$arg'" );
    }

    my @nomatch = 'foo bar' =~ select_re();
    is( scalar @nomatch, 0, "select regexp does not match 'foo bar'" );
};

done_testing;
