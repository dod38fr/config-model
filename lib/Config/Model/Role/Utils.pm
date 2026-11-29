package Config::Model::Role::Utils;

# ABSTRACT: Provide some utilities

use Mouse::Role;
use strict;
use warnings;
use 5.020;

use feature qw/signatures postderef/;
no warnings qw/experimental::signatures experimental::postderef/;

sub _resolve_arg_shortcut ($args, @param_list) {
    return $args->@* > @param_list ? $args->@*
         :                           map { $_ => shift @$args; } @param_list;
}

my $quoted_string = qr/
                          (?: "(?: \\" | [^"] )*? ") | # double quoted string
                          (?: '(?: \\' | [^'] )*? ')   # single quoted string
                      /x;

sub quoted_string_re {
    return $quoted_string;
}

# unlike the regexp in Loader.pm, this one does not capture.
my $function_args = qr/(?:
                           \(                          # opening (
                               (?:
                                   $quoted_string ,? | # quoted string, maybe with a comma
                                   [^)"']+             # or any other char except ) or a quoted string
                               )*                      # many times
                           \)                          # closing )
                       )/x;

sub _split_string ($str) {
    # do a split on ' ' but take quoted string and () into account
    return (
        $str =~ m/
         (         # begin of *one* command
          (?:        # group parts of a command (e.g ...:...=... )
           (?:[^\s("']+)  # match anything but a space, ( and a quote
           | $quoted_string
           | $function_args
          )+      # can have several parts in one command
         )        # end of *one* command
        /gx    # 'g' means that all commands are fed into @command array
    );
}

1;
