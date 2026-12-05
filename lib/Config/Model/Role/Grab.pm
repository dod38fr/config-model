package Config::Model::Role::Grab;

# ABSTRACT: Role to grab data from elsewhere in the tree

use Mouse::Role;
use strict;
use warnings;
use Carp;
use 5.20.0;

use List::MoreUtils qw/any/;
use Mouse::Util;
use Log::Log4perl qw(get_logger :levels);

use Config::Model::Utils qw/resolve_arg_shortcut/;
use Config::Model::StringUtils qw/quoted_string_re split_string/;
use feature qw/signatures postderef/;
no warnings qw/experimental::signatures experimental::postderef/;


my $logger = get_logger("Grab");

sub unquote (@in) {
    for (@in) {
        if (defined $_) {
            s/\\\\/\\/g;
            s/^"// && s/"$// && s!\\"!"!g;
            s/^'// && s/'$// && s!\\'!'!g;
        }
    };
    return @in;
}

my $quoted_string = quoted_string_re();

my $select_re = qr/
                      \(
                      \s*($quoted_string|[\w:-]+)\s+
                      ([^\s]+)
                      \s+($quoted_string)\s*
                      \)
                  /x;

sub _split_cmd ($cmd) {
    $logger->trace("split on: ->$cmd<-");

    my $function_args = qr/(?:
                               \(                          # opening (
                               (?:
                                   $quoted_string ,? | # quoted string, maybe with a comma
                                   [^)"']+             # or any other char expect ) or a quoted string
                               )+                      # many times
                               \)                          # closing )
                           )/x;

    # split in name, action, arg
    my @command =
        $cmd =~ /
                    ($quoted_string | \w[\w-]*)? # element name can be alone
                    (?:
                        (:\.\w+|:) # action
                        (
                            $function_args  # capture parameters between ( )
                        |
                            $quoted_string |
                            (?:[\w:\/\.\-\+]+)
                        )
                    )?
                /x ;

    #return @command;
    return unquote(@command);
}

## Navigation

# accept commands like
# item:b -> go down a node, create a new node if necessary
# - climbs up
# ! climbs up to the top

# Now returns an object and not a value !

sub grab ($self, @args) {
    my %args = resolve_arg_shortcut(\@args, 'steps');
    my ( $steps, $mode, $autoadd, $type, $grab_non_available, $check ) =
        ( undef, 'strict', 1, undef, 0, 'yes' );

    $steps              = delete $args{steps} // delete $args{step};
    $mode               = delete $args{mode} if defined $args{mode};
    $autoadd            = delete $args{autoadd} if defined $args{autoadd};
    $grab_non_available = delete $args{grab_non_available}
        if defined $args{grab_non_available};
    $type  = delete $args{type};                           # node, leaf or undef
    $check = $self->_check_check( delete $args{check} );

    if ( defined $args{strict} ) {
        carp "grab: deprecated parameter 'strict'. Use mode";
        $mode = delete $args{strict} ? 'strict' : 'adaptative';
    }

    Config::Model::Exception::User->throw(
        object  => $self,
        message => "grab: unexpected parameter: " . join( ' ', keys %args ) ) if %args;

    Config::Model::Exception::Internal->throw(
        error => "grab: steps parameter must be a string " . "or an array ref" )
        unless ref $steps eq 'ARRAY' || ! ref $steps;

    # accept commands, grep remove empty items left by spurious spaces
    my $huge_string = ref $steps ? join( ' ', @$steps ) : $steps;
    return $self unless $huge_string;

    my @command = split_string($huge_string);

    my @saved = @command;

    $logger->trace(
        "grab: executing '",
        join( "' '", @command ),
        "' on object '",
        $self->name, "'"
    );

    my @found = ($self);

COMMAND:
    while (@command) {
        last if $mode eq 'step_by_step' and @saved > @command;

        my $cmd = shift @command;

        my $obj = $found[-1];
        $logger->trace( "grab: executing cmd '$cmd' on object '", $obj->name, "($obj)'" );

        if ( $cmd eq '!' ) {
            push @found, $obj->grab_root();
            next;
        }

        if ( $cmd =~ /^!([\w:]*)/ ) {
            my $ancestor = $obj->grab_ancestor($1);
            if ( defined $ancestor ) {
                push @found, $ancestor;
                next;
            }
            else {
                Config::Model::Exception::AncestorClass->throw(
                    object => $obj,
                    info   => "grab called from '"
                        . $self->name
                        . "' with steps '@saved' looking for class $1"
                ) if $mode eq 'strict';
                return;
            }
        }

        if ( $cmd =~ /^\?(\w[\w-]*)/ ) {
            push @found, $obj->grab_ancestor_with_element_named($1);
            $cmd =~ s/^\?//;    #remove the go up part
            unshift @command, $cmd;
            next;
        }

        if ( $cmd eq '-' ) {
            if ( defined $obj->parent ) {
                push @found, $obj->parent;
                next;
            }
            else {
                $logger->debug( "grab: ", $obj->name, " has no parent" );
                return $mode eq 'adaptative' ? $obj : undef;
            }
        }

        unless ( $obj->isa('Config::Model::Node')
            or $obj->isa('Config::Model::WarpedNode') ) {
            Config::Model::Exception::Model->throw(
                object  => $obj,
                message => "Cannot apply command '$cmd' on leaf item"
                    . " (full command is '@saved')"
            );
        }

        my ( $name, $action, $arg ) = _split_cmd($cmd);

        if ( defined $arg and $arg =~ /^"/ and $arg =~ /"$/ ) {
            $arg =~ s/^"//;    # remove leading quote
            $arg =~ s/"$//;    # remove trailing quote
        }

        {
            no warnings "uninitialized"; ## no critic (TestingAndDebugging::ProhibitNoWarnings)
            $logger->debug("grab: cmd '$cmd' -> name '$name', action '$action', arg '$arg'");
        }

        unless ( $obj->has_element(name => $name, autoadd => $autoadd) ) {
            if ( $mode eq 'step_by_step' ) {
                return wantarray ? ( undef, @command ) : undef;
            }
            elsif ( $mode eq 'loose' ) {
                return;
            }
            elsif ( $mode eq 'adaptative' ) {
                last;
            }
            else {
                Config::Model::Exception::UnknownElement->throw(
                    object   => $obj,
                    element  => $name,
                    function => 'grab',
                    autoadd  => $autoadd,
                    info     => "grab called from '" . $self->name . "' with steps '@saved'"
                );
            }
        }

        unless (
            $grab_non_available
            or $obj->is_element_available(
                name       => $name,
            )
            ) {
            if ( $mode eq 'step_by_step' ) {
                return wantarray ? ( undef, @command ) : undef;
            }
            elsif ( $mode eq 'loose' ) {
                return;
            }
            elsif ( $mode eq 'adaptative' ) {
                last;
            }
            else {
                Config::Model::Exception::UnavailableElement->throw(
                    object   => $obj,
                    element  => $name,
                    function => 'grab',
                    info     => "grab called from '" . $self->name . "' with steps '@saved'"
                );
            }
        }

        my $next_obj = $obj->fetch_element(
            name          => $name,
            check         => $check,
            autoadd       => $autoadd,
            accept_hidden => $grab_non_available
        );

        # create list or hash element only if autoadd is true
        if (    defined $action
            and $autoadd == 0
            and not $next_obj->exists($arg) ) {
            return if $mode eq 'loose';
            Config::Model::Exception::UnknownId->throw(
                object   => $obj->fetch_element($name),
                element  => $name,
                id       => $arg,
                function => 'grab'
            ) unless $mode eq 'adaptative';
            last;
        }

        if ( defined $action and not $next_obj->isa('Config::Model::AnyId') ) {
            return if $mode eq 'loose';
            Config::Model::Exception::Model->throw(
                object  => $obj,
                message => "Cannot apply command '$cmd' on non hash or non list item"
                    . " (full command is '@saved'). item is '"
                    . $next_obj->name . "'"
            );
            last;
        }

        if (defined $action and $action eq ':.select') {
            if ($self->find_selected_item($mode, $next_obj, \@found, $arg)) {
                next COMMAND;
            }
            else {
                return;
            }
        }

        # action can only be :
        if (defined $action and $action eq ':') {
            $next_obj = $next_obj->fetch_with_id(index => $arg, check => $check) if defined $action;

        }
        elsif (defined $action) {
            Config::Model::Exception::User->throw(
                message => "Unexpected action «$action» found in command ".
                "«$huge_string». Check for mismatched quotes."
            );
        }

        push @found, $next_obj;
    }

    # check element type
    if ( defined $type ) {
        my @allowed = ref $type ? @$type : ($type);
        while ( @found and not any {$found[-1]->get_type eq $_} @allowed ) {
            Config::Model::Exception::WrongType->throw(
                object        => $found[-1],
                function      => 'grab',
                got_type      => $found[-1]->get_type,
                expected_type => $type,
                info          => "requested with steps '$steps'"
            ) if $mode ne 'adaptative';
            pop @found;
        }
    }

    my $return = $found[-1];
    $logger->debug( "grab: returning object '", $return->name, "($return)'" );
    return wantarray ? ( $return, @command ) : $return;
}

sub find_selected_item ($self, $mode, $next_obj, $found, $arg) {
    my ($path, $op, $qvalue) = $arg =~ $select_re;

    if ($op ne 'eq') {
        Config::Model::Exception::User->throw(
            message => "Cannot use operator '$op' on select command '$arg'. "
            . "Only 'eq' operator is supported."
        );
    }

    $logger->trace("select: path '$path', op '$op', arg '$qvalue'");
    my ($value) = unquote($qvalue);

    foreach my $candidate ($next_obj->fetch_all() ) {
        if ($candidate->grab_value($path) eq $value) {
            $logger->trace("select$arg returns node " . $candidate->location);
            $next_obj = $candidate;
            push $found->@*, $next_obj;
            return 1;
        }
    }

    my $msg = "could not find item from '". $next_obj->name
        . "' with .select($path $op $qvalue)";
    $logger->debug($msg);

    return if $mode eq 'loose';
    Config::Model::Exception::User->throw(message => $msg);
    return;
}

sub grab_value ($self, @args) {
    my %args = resolve_arg_shortcut(\@args, 'steps');

    my $obj = $self->grab(%args);

    # Pb: may return a node. add another option to grab ??
    # to get undef value when needed?

    return if ( $args{mode} and $args{mode} eq 'loose' and not defined $obj );

    if (not $obj->isa("Config::Model::Value")
        and not $obj->isa("Config::Model::CheckList")
    ) {
        Config::Model::Exception::User->throw(
            object  => $self,
            message => "Cannot get a value from '". $obj->location . "'. ",
            info    => "grab arguments are '".join( "' '", @args ) . "'."
        );
    }

    my $value = $obj->fetch;
    if ( $logger->is_debug ) {
        my $str = defined $value ? $value : '<undef>';
        $logger->debug( "grab_value: returning value $str of object '", $obj->name );
    }
    return $value;
}

sub grab_annotation ($self, @args) {
    return $self->grab(@args)->annotation;
}

sub grab_root {
    my $self = shift;
    return defined $self->parent
        ? $self->parent->grab_root
        : $self;
}

sub grab_ancestor {
    my $self = shift;
    my $class = shift || die "grab_ancestor: missing ancestor class";

    return $self if $self->get_type eq 'node' and $self->config_class_name eq $class;

    return $self->{parent}->grab_ancestor($class) if defined $self->{parent};
    return;
}

#internal. Used by grab with '?xxx' steps
sub grab_ancestor_with_element_named {
    my ( $self, $search, $type ) = @_;

    my $obj = $self;

    while (1) {
        $logger->debug(
            "grab_ancestor_with_element_named: executing cmd '?$search' on object " . $obj->name );

        my $obj_element_name = $obj->element_name;

        if (    $obj->isa('Config::Model::Node')
            and $obj->has_element( name => $search, type => $type, autoadd => 0 ) ) {

            # object contains the search element, we need to grab the
            # searched object (i.e. the '?foo' part is done
            return $obj;
        }
        elsif ( defined $obj->parent ) {

            # going up
            $obj = $obj->parent;
        }
        else {
            # there's no more up to go to...
            Config::Model::Exception::Model->throw(
                object => $self,
                error  => "Error: cannot grab '?$search'" . "from " . $self->name
            );
        }
    }
    return; # should never be reached...
}

1;

__END__

=head1 SYNOPSIS

  $root->grab('foo:2 bar');
  $root->grab(steps => 'foo:2 bar');
  $root->grab(steps => 'foo:2 bar', type => 'leaf');
  $root->grab_value(steps => 'foo:2 bar');
  $root->grab_value(steps => '"a.string"'); # contains . in name -> quote

=head1 DESCRIPTION

Role used to let a tree item (i.e. node, hash, list or leaf) to grab
another item or value from the configuration tree using a path (a bit
like an xpath path with a different syntax).


=head1 METHODS

=head2 grab

Grab an object from the configuration tree.

Parameters are:

=over

=item C<steps> (or C<step>)

A string indicating the steps to follow in the tree to find the
required item. (mandatory)

=item C<mode>

When set to C<strict>, C<grab> throws an exception if no object is found
using the passed string. When set to C<adaptative>, the object found last is
returned. For instance, for the steps C<good_step wrong_step>, only
the object held by C<good_step> is returned. When set to C<loose>, grab
returns undef in case of problem. (default is C<strict>)

=item C<type>

Either C<node>, C<leaf>, C<hash> or C<list> or an array ref containing these
values. Returns only an object of
requested type. Depending on C<strict> value, C<grab> either
throws an exception or returns the last object found with the requested type.
(optional, default to C<undef>, which means any type of object)

Examples:

 $root->grab(steps => 'foo:2 bar', type => 'leaf')
 $root->grab(steps => 'foo:2 bar', type => ['leaf','check_list'])

=item C<autoadd>

When set to 1, C<hash> or C<list> configuration elements are created
when requested by the passed steps. (default is 1).

=item grab_non_available

When set to 1, C<grab> returns an object even if this one is not
available. I.e. even if this element was warped out. (default is 0).

=back

The C<steps> parameters is made of the following items separated by
spaces:

=over 8

=item -

Go up one node

=item !

Go to the root node.

=item !Foo

Go up the configuration tree until the C<Foo> configuration class is found. Raise an exception if
no C<Foo> class is found when root node is reached.

=item xxx

Go down using C<xxx> element. Quotes must be used if element name is
not alphanumeric.

=item xxx:yy

Go down using C<xxx> element and id C<yy> (valid for hash or list elements).
 Quotes must be used if id is not alphanumeric.

=item xxx:.select(yyy eq "some_value")

Only for list of nodes. Go down C<xxx> element and choose the id
according to the value of C<yyy> element B<inside> of the node. The
first matching element is used.

For instance, here's the greb instruction with C<.select()> to get the
I<short-name> of a I<FileStanza> element where the first item in
I<Files> list is I<foo.c>:

  FileStanza:.select(Files:0 eq 'foo.c') short-name

=item ?xxx

Go up the tree until a node containing element C<xxx> is found. Then go down
the tree like item C<xxx>.

C<?xxx:yy> goes up the tree the same way. But no check is done to see
if id C<yy> key actually exists or not. Only the element C<xxx> is
considered when going up the tree.

=back

=head2 grab_value

Like L</grab>, but returns the value of a leaf or check_list object, not
just the leaf object.

C<grab_value> raises an exception if following the steps ends on anything but a
leaf or a check_list.

=head2 grab_annotation

Like L</grab>, but returns the annotation of an object.

=head2 grab_root

Returns the root of the configuration tree.

=head2 grab_ancestor

Parameter: a configuration class name

Go up the configuration tree until a node using the configuration
class is found. Returns the found node or undef.

Example:

  # returns a Config::Model::Node object for a Systemd::Service config class
  $self->grab('Systemd::Service');

=cut
