package Config::Model::StringUtils;

use strict;
use warnings;
use 5.020;
use parent 'Exporter';

use feature qw/signatures postderef/;
no warnings qw/experimental::signatures experimental::postderef/;

our @EXPORT_OK = qw(quoted_string_re split_string select_re);

my $quoted_string = qr/
                          (?: "(?: \\" | [^"] )*? ") | # double quoted string
                          (?: '(?: \\' | [^'] )*? ')   # single quoted string
                      /x;

sub quoted_string_re {
    return $quoted_string;
}

my $select_re = qr/
                      \(?
                      \s*($quoted_string|[\w:-]+)\s+
                      ([^\s]+)
                      \s+($quoted_string)\s*
                      \)?
                  /x;

sub select_re {
    return $select_re;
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

# ABSTRACT: Provide string utilities

__END__

=head1 SYNOPSIS

 use Config::Model::StringUtils qw/quoted_string_re split_string select_re/;

 my $quoted_string = quoted_string_re();
 my $select_re     = select_re();

 my @tokens = split_string('foo bar "baz qux" kludge=(a, "b c")');

=head1 DESCRIPTION

This module provides small string parsing utilities used by
L<Config::Model> to split the user commands accepted by
L<Config::Model::Loader> and L<Config::Model::Role::Grab>.

Nothing is exported by default: functions must be imported explicitly.

=head1 FUNCTIONS

=head2 quoted_string_re

Returns a compiled regular expression (a C<qr//> object) that matches
either a single-quoted or a double-quoted string, including the
surrounding quote characters. Escaped quotes are handled: C<\"> in a
double-quoted string and C<\'> in a single-quoted string. The returned
regular expression does not capture.

For instance:

 my $re = quoted_string_re();
 my ($str) = $text =~ /($re)/;

=head2 select_re

Returns a compiled regular expression (a C<qr//> object) that matches
the argument of a C<.select(...)> command, as used by
L<Config::Model::Role::Grab/grab>. The regular expression captures three
values:

=over

=item 1.

the path of the element to check,

=item 2.

the comparison operator (e.g. C<eq>),

=item 3.

the quoted value to compare with.

=back

For instance:

 my ($path, $op, $qvalue) = $arg =~ select_re();
 # $arg = '(Files:0 eq "foo.c")'
 # or
 # $args = 'Files:0 eq "foo.c"'

=head2 split_string

Parameters: C<( $string )>

Splits C<$string> on whitespace and returns the resulting list of
tokens. Unlike a plain C<split>, whitespace located inside a quoted
string or inside a parenthesized function argument does not split a
token. Quoted strings and parenthesized arguments may be adjacent to
other characters and are kept together with the rest of their token.

For instance:

 my @tokens = split_string('elt:foo="bar baz" elt2:x=( a, "b c" )');
 # @tokens contains:
 #   'elt:foo="bar baz"'
 #   'elt2:x=( a, "b c" )'

The quotes and parentheses are kept in the returned tokens. Unquoting
is left to the caller (see C<unquote> in
L<Config::Model::Role::Grab>).

An empty list is returned when C<$string> is empty or contains only
whitespace. Quotes and parentheses must be balanced: unmatched quotes
or parentheses are not treated as grouping characters.

=head1 AUTHOR

Dominique Dumont, (ddumont at cpan dot org)

=head1 SEE ALSO

L<Config::Model>,
L<Config::Model::Loader>,
L<Config::Model::Role::Grab>

=cut
