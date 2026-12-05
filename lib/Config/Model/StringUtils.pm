package Config::Model::StringUtils;

# ABSTRACT: Provide some utilities

use strict;
use warnings;
use 5.020;
use parent 'Exporter';

use feature qw/signatures postderef/;
no warnings qw/experimental::signatures experimental::postderef/;

our @EXPORT_OK = qw(quoted_string_re split_string);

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

sub split_string ($str) {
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
