package Config::Model::Utils;

# ABSTRACT: Provide some utilities

use strict;
use warnings;
use 5.020;
use parent 'Exporter';

use feature qw/signatures postderef/;
no warnings qw/experimental::signatures experimental::postderef/;

our @EXPORT_OK = qw/resolve_arg_shortcut/;

sub resolve_arg_shortcut ($args, @param_list) {
    return $args->@* > @param_list ? $args->@*
         :                           map { $_ => shift @$args; } @param_list;
}

1;

__END__

=head1 SYNOPSIS

 use Config::Model::Utils qw/resolve_arg_shortcut/;

 sub my_method {
     my ($self, @args) = @_;
     my %args = resolve_arg_shortcut(\@args, 'name', 'value');

     # both calls below yield the same %args:
     #   $obj->my_method('foo', 'bar');
     #   $obj->my_method(name => 'foo', value => 'bar');
 }

=head1 DESCRIPTION

This module provides small internal helpers used by L<Config::Model>
classes. Nothing is exported by default: functions must be imported
explicitly.

=head1 FUNCTIONS

=head2 resolve_arg_shortcut

Parameters: C<( \@args, @param_list )>

Converts the arguments of a method into a named parameter list. This
lets methods accept both a shortened positional form and a regular
named-argument form.

C<\@args> is a reference to the array of arguments received by the
method. C<@param_list> contains the names of the expected parameters,
in order.

If the number of provided arguments is greater than the number of
parameter names, the arguments are assumed to already be a named
parameter list and are returned unchanged. Otherwise, each parameter
name is associated with the corresponding positional argument, and the
resulting C<< name => value >> list is returned.

For instance, given the parameter list C<('name', 'value')>:

 resolve_arg_shortcut(\@args, 'name', 'value')

returns C<< ( name => 'foo', value => 'bar' ) >> when C<@args> is
C<('foo', 'bar')>, and returns C<< ( name => ..., value => ... ) >>
unchanged when C<@args> contains more than two elements (i.e. a named
argument list).

When fewer positional arguments are provided than parameter names, the
missing parameters are set to C<undef>.

=head1 AUTHOR

Dominique Dumont, (ddumont at cpan dot org)

=head1 SEE ALSO

L<Config::Model>

=cut
