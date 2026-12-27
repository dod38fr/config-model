package Config::Model::ListId;

use 5.20.0;
use Mouse;

use Config::Model::Exception;
use Log::Log4perl qw(get_logger :levels);

use Carp;
extends qw/Config::Model::AnyId/;

with "Config::Model::Role::Grab";
with "Config::Model::Role::ComputeFunction";
use Config::Model::Utils qw/resolve_arg_shortcut/;
# this requires backup method from Config::Model::AnyThing
with "Config::Model::Role::WarpSubject";

use feature qw/postderef signatures/;
no warnings qw/experimental::signatures experimental::postderef/;

my $logger = get_logger("Tree::Element::Id::List");
my $user_logger = get_logger("User");

has data => (
    is      => 'rw',
    isa     => 'ArrayRef',
    default => sub { []; },
    traits  => ['Array'],
    handles => {
        _sort_data   => 'sort_in_place',
        _all_data    => 'elements',
        _splice_data => 'splice',
        _data_size => 'count',
    } );

# compatibility with HashId
has index_type => ( is => 'ro', isa => 'Str', default => 'integer' );
has auto_create_ids => ( is => 'rw' );

sub BUILD {
    my $self = shift;

    foreach my $wrong (qw/max_nb min_index default_keys/) {
        Config::Model::Exception::Model->throw(
            object => $self,
            error  => "Cannot use $wrong with " . $self->get_type . " element"
        ) if defined $self->{$wrong};
    }

    if ( delete $self->{migrate_keys_from} ) {
        $user_logger->warn(
            $self->name, "Using migrate_keys_from with ",
            "list element is obsolete and ignored. Use migrate_values_from"
        );
    }

    # Supply the mandatory parameter
    return $self;
}

sub set_properties ($self, @args) {

    $self->SUPER::set_properties(@args);

    # remove unwanted items
    my $data = $self->{data};

    return unless defined $self->{max_index};

    # delete entries that no longer fit the constraints imposed by the
    # warp mechanism
    foreach my $k ( 0 .. $#{$data} ) {
        next unless $k > $self->{max_index};
        $logger->trace( "set_properties: ", $self->name, " deleting index $k" );
        delete $data->[$k];
    }
    return;
}

sub _migrate {
    my $self = shift;

    return if $self->{migration_done};

    # migration must be done *after* initial load to make sure that all data
    # were retrieved from the file before migration.
    return if $self->instance->initial_load;

    $self->{migration_done} = 1;

    if ( $self->{migrate_values_from} ) {
        my $followed = $self->safe_typed_grab( param => 'migrate_values_from', check => 'no' );
        $logger->debug( $self->name, " migrate values from ", $followed->name )
            if $logger->is_debug;
        my $idx = $self->fetch_size;
        foreach my $item ( $followed->fetch_all_indexes ) {
            my $data = $followed->fetch_with_id($item)->dump_as_data( check => 'no' );
            $self->fetch_with_id( $idx++ )->load_data($data);
        }
    }
    return;
}

sub get_type {
    my $self = shift;
    return 'list';
}

sub get_info {
    my $self         = shift;

    my @items = (
        'type: ' . $self->get_type,
        'index: ' . $self->index_type,
        'cargo: ' . $self->cargo_type,
    );

    if ( $self->cargo_type eq 'node' ) {
        push @items, "cargo class: " . $self->config_class_name;
    }

    if ( $self->cargo_type eq 'leaf' ) {
        push @items, "leaf value type: " . ( $self->get_cargo_info('value_type') || '' );
    }

    foreach my $what (qw/min_index max_index/) {
        my $v   = $self->$what();
        my $str = $what;
        $str =~ s/_/ /g;
        push @items, "$str: $v" if defined $v;
    }

    return @items;
}

# important: return the actual size (not taking into account auto-created stuff)
sub fetch_size {
    my $self = shift;
    return scalar @{ $self->{data} };
}

sub _fetch_all_indexes {
    my $self = shift;
    my $data = $self->{data};
    return scalar @$data ? ( 0 .. $#$data ) : ();
}

# fetch without any check
sub _fetch_with_id {
    my ( $self, $idx ) = @_;
    return $self->{data}[$idx];
}

sub fetch_gist ($self) {
    my @v = map {
        $self->fetch_with_id($_)->fetch_gist
    } $self->fetch_all_indexes(check => 'no');

    my $str = join(",", @v);
    $str = substr( $str, 0, 15 ) . '...' if length($str) > 15;
    return $str;
}

sub load {
    my ( $self, $string, %args ) = @_;
    my $check = $self->_check_check( $args{check} );    # I write too many checks.

    my @set;
    my $cmd   = $string;
    $logger->debug( "load: ", $self->name, " called with ->$string<-" );

    my $regex = qr/^(
                    (?:
                      "(?: \\" | [^"] )*?" # quoted string
                    )
                    |
                    [^,]+ # plain string delimited by comma
                   )
                  /x;

    while ( length($string) ) {
        $string =~ s/$regex// or last;
        my $tmp = $1;

        # cleanup quoted string: remove surrounding quotes and escapes
        $tmp =~ s/^"|"$//g if defined $tmp;
        $tmp =~ s/\\"/"/g  if defined $tmp;
        push @set, $tmp;

        last unless length($string);
    }
    continue {
        $string =~ s/^,// or last;
    }

    if ( length($string) ) {
        Config::Model::Exception::Load->throw(
            object  => $self,
            command => $cmd,
            message => "unexpected load command '$cmd', left '$cmd'"
        );
    }

    $self->store_set(\@set, check => $check);
    return;
}

sub store_set ($self, @raw_args) {
    my (@v, %args);

    if (ref $raw_args[0] eq 'ARRAY') {
        @v    = shift(@raw_args)->@*;
        %args = @raw_args;
    }
    else {
        @v = @raw_args;
        %args = ( check => 'yes' );
    }

    if ($logger->is_debug) {
        $logger->debug($self->name, " store_set called with ".map {"«$_» "} map { $_ // "<undef>" } @v);
    }

    my @comments = @{ $args{comment} || [] };
    my $idx = 0;
    foreach my $value (@v) {
        my $v_obj = $self->fetch_with_id( $idx++ );
        $v_obj->store( %args, value => $value );
        $v_obj->annotation( shift @comments ) if @comments;
    }

    # and delete unused items
    $self->_prune_above_idx($idx);
    return;
}

sub _prune_above_idx {
    my ($self, $idx) = @_;
    # and delete unused items
    my $ref = $self->{data};
    while (scalar @$ref > $idx) {
        $logger->debug($self->name, " pruning idx ", $#$ref);
        $self->delete($#$ref);
    }
    return;
}

# store without any check
sub _store {
    my ( $self, $idx, $value ) = @_;
    return $self->{data}[$idx] = $value;
}

sub _defined {
    my ( $self, $key ) = @_;
    croak "argument '$key' is not numeric" unless $key =~ /^\d+$/;
    return defined $self->{data}[$key];
}

sub _exists {
    my ( $self, $idx ) = @_;
    return exists $self->{data}[$idx];
}

sub _delete {
    my ( $self, $idx ) = @_;
    return delete $self->{data}[$idx];
}

sub _clear ($self) {
    $self->{data} = [];
    return;
}

sub move ($self, $from, $to, %args) {
    my $check = $self->_check_check( $args{check} );

    my $moved = $self->fetch_with_id($from);
    $self->_delete($from);
    delete $self->{warning_hash}{$from};

    my $ok = $self->check_idx($to);
    if ( $ok or $check eq 'no' ) {
        $self->_store( $to, $moved );
        $moved->index_value($to);
        $self->notify_change( note => "moved from index $from to $to" );
        my $imode = $self->instance->get_data_mode;
        $self->set_data_mode( $to, $imode );
    }
    else {
        # restore moved item where it came from
        $self->_store( $from, $moved );
        if ( $check ne 'skip' ) {
            Config::Model::Exception::WrongValue->throw(
                error  => join( "\n\t", @{ $self->{error} } ),
                object => $self
            );
        }
    }
    return;
}

# list only methods
## no critic (Subroutines::ProhibitBuiltinHomonyms)
sub push ($self, @args) {
    $self->_assert_leaf_cargo;
    my $idx = $self->fetch_size;
    map { $self->fetch_with_id( $idx++ )->store($_); } @args;
    return;
}

# list only methods
sub push_x ($self, %args) {
    $self->_assert_leaf_cargo;
    my $check = delete $args{check}  || 'yes';
    my $v_arg = delete $args{values} || delete $args{value};
    my @v    = ref($v_arg) ? @$v_arg : ($v_arg);
    my $anno = delete $args{annotation};
    my @a    = ref($anno) ? @$anno : $anno ? ($anno) : ();

    croak( "push_x: unexpected parameter ", join( ' ', keys %args ) ) if %args;

    my $idx = $self->fetch_size;
    while (@v) {
        my $val = shift @v;
        my $obj = $self->fetch_with_id( $idx++ );
        $obj->store($val);
        $obj->annotation( shift @a ) if @a;
    }
    return;
}

sub unshift ($self, @args) {
    $self->insert_at(0, @args);
    return;
}

sub insert_at ($self, $idx, @args) {
    $self->_assert_leaf_cargo;

    # check if max_idx is respected
    $self->check_idx( $self->fetch_size + scalar @args );

    # make room at the beginning of the array
    $self->_splice_data( $idx, 0, (undef) x scalar @args );
    my $i = $idx;
    map { $self->fetch_with_id( $i++ )->store($_); } @args;

    $self->_reindex($idx);
    return;
}

sub insert_before ($self, $val, @args) {
    my $test = ref($val) eq 'Regexp' ? sub ($in) { $in =~ /$val/ }
        :                              sub ($in) { $in eq $val };

    $self->_assert_leaf_cargo;

    my $point = 0;
    foreach my $v ( $self->fetch_all_values ) {
        last if $test->($v);
        $point++;
    }

    $self->insert_at($point, @args);
    return;
}

sub insort ($self, @args) {
    $self->_assert_leaf_cargo;
    my @insert = sort @args;

    my $point = 0;
    foreach my $v ( $self->fetch_all_values ) {
        while ( @insert and $insert[0] lt $v ) {
            $self->insert_at( $point++, shift @insert );
        }
        $point++;
    }
    $self->push(@insert) if @insert;
    return;
}

sub store ($self, @args) {
    return $self->push_x(@args);
}

sub _assert_leaf_cargo {
    my $self = shift;

    my $ct = $self->cargo_type;

    Config::Model::Exception::User->throw(
        object => $self,
        error  => "Cannot call sort on list of $ct"
    ) unless $ct eq 'leaf';
    return;
}

sub sort_algorithm {
    return sub { $_[0]->fetch_gist cmp $_[1]->fetch_gist; };
}

## no critic (Subroutines::ProhibitBuiltinHomonyms)
sub sort {
    my $self = shift;

    $self->_sort_data( $self->sort_algorithm );

    my $has_changed = $self->_reindex;
    $self->notify_change( note => "sorted" ) if $has_changed;
    return;
}

sub _reindex ($self, $from = 0) {
    my $has_changed = 0;

    my $size = $self->_data_size;
    my $i = $from;
    while ( $i < $size ) {
        my $o = $self->_fetch_with_id($i);
        next unless defined $o;
        $has_changed = 1 if $o->index_value != $i;
        $o->index_value( $i++ );
    }
    return $has_changed;
}

sub swap {
    my $self = shift;
    my $ida  = shift;
    my $idb  = shift;

    my $obja = $self->{data}[$ida];
    my $objb = $self->{data}[$idb];

    # swap the index values contained in the objects
    my $obja_index = $obja->index_value;
    $obja->index_value( $objb->index_value );
    $objb->index_value($obja_index);

    # then swap the objects
    $self->{data}[$ida] = $objb;
    $self->{data}[$idb] = $obja;

    $self->notify_change( note => "swapped index $ida and $idb" );
    return;
}

#die "check index number after wap";

sub remove {
    my $self = shift;
    my $idx  = shift;

    Config::Model::Exception::User->throw(
        object => $self,
        error  => "Non numeric index for list: $idx"
    ) unless $idx =~ /^\d+$/;

    $self->delete_data_mode( index => $idx );
    my $note = "removed idx $idx";
    if ( $self->{cargo}{type} eq 'leaf' ) {
        $note .= ' ("' . $self->fetch_summary($idx) . '")';
    }
    $self->notify_change(note => $note);
    splice @{ $self->{data} }, $idx, 1;
    $self->_reindex($idx);
    return;
}

#internal
sub auto_create_elements {
    my $self = shift;

    my $auto_nb = $self->auto_create_ids;
    return unless defined $auto_nb;

    $logger->debug( $self->name, " auto-creating $auto_nb elements" );

    Config::Model::Exception::Model->throw(
        object => $self,
        error  => "Wrong auto_create argument for list: $auto_nb"
    ) unless $auto_nb =~ /^\d+$/;

    my $auto_p = $auto_nb - 1;

    # create empty slots
    map { $self->{data}[$_] = undef unless defined $self->{data}[$_]; } ( 0 .. $auto_p );
    return;
}

# internal
sub create_default {
    my $self = shift;

    return if @{ $self->{data} };

    # list is empty so create empty element for default keys
    my $def = $self->get_default_keys;
    map { $self->{data}[$_] = undef } @$def;
    return;
}

sub load_data ($self, @args) {
    my %args = resolve_arg_shortcut(\@args, 'data');
    my $raw_data = delete $args{data};
    my $check    = $self->_check_check( $args{check} );

    my $data =
          ref($raw_data) eq 'ARRAY' ? $raw_data
        : $args{split_reg} ? [ split $args{split_reg}, $raw_data ]
        : defined $raw_data ? [$raw_data]
        :                     undef;

    Config::Model::Exception::LoadData->throw(
        object     => $self,
        message    => "load_data called with non expected data. Expected array ref or scalar",
        wrong_data => $raw_data,
    ) unless defined $data;

    my $idx = 0;
    $logger->info( "ListId load_data (", $self->location, ") will load idx ", "0..$#$data" );
    foreach my $item (@$data) {
        my $obj = $self->fetch_with_id( $idx );
        # increment idx only if the value was accepted. This allow to
        # prune the array to the right size.
        $idx += $obj->load_data( %args, data => $item );
    }

    # and delete unused items
    $self->_prune_above_idx($idx);
    return 1;
}

__PACKAGE__->meta->make_immutable;

1;

# ABSTRACT: Handle list element for configuration model

__END__

=head1 SYNOPSIS

See L<Config::Model::AnyId/SYNOPSIS>

=head1 DESCRIPTION

This class provides list elements for a L<Config::Model::Node>.

=head1 CONSTRUCTOR

ListId object should not be created directly.

=head1 List model declaration

See
L<model declaration section|Config::Model::AnyId/"Hash or list model declaration">
from L<Config::Model::AnyId>.

=head1 Methods

=head2 get_type

Returns C<list>.

=head2 fetch_size

Returns the number of elements of the list.

=head2 fetch_gist

Returns the gist of the array, i.e. a string containing the
list of value gist, truncated to 15 char.

This applies to list of values or to list of nodes.

The gist value should be used in UI or in user messages, but should
not be persisted.

=head2 load

Parameters: C<< (string, [ check => 'no' ] ) >>

Store a set of values passed as a comma separated list of values.
Values can be quoted strings. (i.e C<"a,a",b> yields
C<('a,a', 'b')> list).

C<check> can be yes, no or skip

=head2 store_set

Store a set of values (passed as list)

If tinkering with check is required, use the following way :

 store_set ( \@v , check => 'skip' );

=head2 move

Parameters: C<< ( from_index, to_index, [ check => 'no' ) >>

Move an element within the list. C<check> can be 'yes' 'no' 'skip'

=head2 push

Parameters: C<< ( value1, [ value2 ... ] ) >>

push some values at the end of the list.

=head2 push_x

Parameters: C<< ( values => [ v1','v2', ...] ,  ...  ) >>

Like push with extended options. Options are:

=over

=item check

Check value validaty. Either C<yes> (default), C<no>, C<skip>

=item values

Values to push (array_ref)

=item value

Single value to push

=item annotation

=back

=head2 unshift

Parameters: C<< ( value1, [ value2 ... ] ) >>

unshift some values at the end of the list.

=head2 insert_at

Parameters: C<< ( idx, value1, [ value2 ... ] ) >>

unshift some values at index idx in the list.

=head2 insert_before

Parameters: C<< ( ( val | qr/stuff/ ) , value1, [ value2 ... ] ) >>

unshift some values before value equal to C<val> or before value matching C<stuff>.

=head2 insort

Parameters: C<< ( value1, [ value2 ... ] ) >>

Insert C<zz> value on C<xxx> list so that existing alphanumeric order is preserved.
C<insort> yields unpexpected results when called on an unsorted list.

This method cannot be used on a list of nodes.

=head2 store

Equivalent to push_x. This method is provided to help write
configuration parser, so the call is the same when dealing with leaf or
list values. Prefer C<push_x> when practical.

=over 4

=item check

C<yes>, C<no> or C<skip>

=item annotation

list ref of annotation to store with the list values

=back

Example:

 $elt->push_x (
    values => [ 'v1','v2' ] ,
    annotation => [ 'v1 comment', 'v2 comment' ],
    check => 'skip'
 );

=head2 sort

Sort the content of the list according to the gist of the value. The
gist of a value is a very rough summary of its content. See
L<Config::Model::Value/"fetch_gist">,
L<Config::Model::HashId/"fetch_gist">,
L<Config::Model::ListId/"fetch_gist"> and
L<Config::Model::CheckList/"fetch_gist">.

The gist of a node is also a summary of the node content, but the gist
is defined in the model of the Node. See C<gist> item in
L<Config::Mode::Node/"Configuration class declaration"> and
L<Config::Model::Node/"fetch_gist">.

=head2 swap

Parameters: C<< ( ida , idb ) >>

Swap 2 elements within the array

=head2 remove

Parameters: C<< ( idx ) >>

Remove an element from the list. Equivalent to C<splice @list,$idx,1>

=head2 load_data

Parameters: C<< ( data => ( ref | scalar ) [, check => ... ] [ , split_reg => $re ] ) >>

Clear and load list from data contained in the C<data> array ref. If a scalar or a hash ref
is passed, the list is cleared and the data is stored in
the first element of the list. If split_reg is specified, the scalar is split
to load the array.

For instance

   $elt->load_data( data => 'foo,bar', split_reg => qr(,) ) ;

loads C< [ 'foo','bar']> in C<$elt>

=head2 sort_algorithm

Returns a sub used to sort the list elements. By default, this sub
sorts according the gist value. See L</sort> and L<perlfunc/sort> for
details. This method can be overridden to alter sort order.

=head2 get_info

Returns a list of information related to the list. See
L<Config::Model::Value/get_info> for more details.

=head1 AUTHOR

Dominique Dumont, (ddumont at cpan dot org)

=head1 SEE ALSO

L<Config::Model::Model>,
L<Config::Model::Instance>,
L<Config::Model::AnyId>,
L<Config::Model::HashId>,
L<Config::Model::Value>

=cut
