package Config::Model::DumpAsYaml;

use Carp;
use strict;
use warnings;
use boolean;
use v5.20;

use List::Util qw/max/;
use YAML::PP 0.024;
use YAML::PP::Common qw/YAML_LITERAL_SCALAR_STYLE
                        YAML_FLOW_MAPPING_STYLE
                        YAML_FLOW_SEQUENCE_STYLE
                        PRESERVE_FLOW_STYLE
                        PRESERVE_ORDER
                        PRESERVE_SCALAR_STYLE/;

use Config::Model::Exception;
use Config::Model::ObjTreeScanner;

use feature qw/postderef signatures/;
no warnings qw/experimental::postderef experimental::signatures/;


sub new {
    bless {}, shift;
}

sub to_boolean ($v) {
    # do not change boolean written as yes/no or literal true/false
    return $v =~ /^[01]$/ ? boolean($v) : $v ;
}

sub dump_as_yaml_pp ($self, %args) {
    my $dump_node = delete $args{node}
        || croak "dump_as_yaml: missing 'node' parameter";
    my $mode = delete $args{mode} // '';
    my $ordered_hash_as_list_of_hashes = delete $args{ordered_hash_as_list_of_hashes} // 0;
    my $ordered_hash_key_name = delete $args{ordered_hash_key_name} // 'name';

    my $yp = YAML::PP->new(
        preserve => PRESERVE_ORDER | PRESERVE_SCALAR_STYLE | PRESERVE_FLOW_STYLE,
        boolean => 'boolean',
    );

    my $fetch_mode = $mode // 'custom';

    my $std_cb = sub  ($scanner, $data_r, $obj, $element, $index, $value_obj) {
        my $v = $value_obj->fetch(mode => $fetch_mode);
        my $vt = $value_obj->value_type;

        if (not defined $v) {
            return;
        }

        if ($vt eq 'string' and $v =~ /\n/) {
            $$data_r = $yp->preserved_scalar($v, style => YAML_LITERAL_SCALAR_STYLE );
        }
        elsif ($vt eq 'integer' or $vt eq 'number') {
            $data_r->$* = $v + 0; # force number
        }
        elsif ($vt eq 'boolean') {
            # transform boolean type in boolean object
            $$data_r = to_boolean($v);
        }
        else {
            $$data_r = $v;
        }
    };

    my $check_list_element_cb = sub ($scanner, $data_r, $node, $element_name, @check_items) {
        my $a_ref = $node->fetch_element($element_name)->get_checked_list;

        # don't store empty checklist
        if (@$a_ref) {
            $$data_r = $yp->preserved_sequence($a_ref, style => YAML_FLOW_SEQUENCE_STYLE );
        }
    };

    # ordered hash is written as list of { $key => $name, value =>
    # $value} for leaf cargo type, or a list of { $key => $name, %v }
    # for node cargo type.
    my $ordered_list_of_hash_element_cb = sub ($scanner, $data_ref, $node, $element_name, @keys) {
        my $force_write = $node->fetch_element($element_name)->write_empty_value;
        my $elt_type = $node->fetch_element($element_name)->get_cargo_type;

        # resume exploration but pass a ref on $data_ref hash element
        # instead of data_ref
        my @res;
        foreach my $k (@keys) {
            my $v;
            $scanner->scan_hash( \$v, $node, $element_name, $k );

            # don't create the key if $v is undef
            if (defined $v or $force_write) {
                # preserve order inside the ref, mostly useful for tests
                my $ref = $yp->preserved_mapping({});
                $ref->{$ordered_hash_key_name} = $k;
                if ($elt_type =~ /node/) {
                    # merge $v hash into $ref
                    while (my ($subk, $subv) = each $v->%*) {
                        $ref->{$subk} = $subv;
                    }
                }
                else {
                    $ref->{value} = $v;
                }
                push @res, $ref;
            }
        } ;

        if (@res) {
            $data_ref->$* = \@res;
        }
    };

    my $yamp_pp_hash_element_cb = sub ($scanner, $data_ref, $node, $element_name, @keys) {
        my $force_write = $node->fetch_element($element_name)->write_empty_value;

        # resume exploration but pass a ref on $data_ref hash element
        # instead of data_ref
        my @res;
        foreach my $k (@keys) {
            my $v;
            $scanner->scan_hash( \$v, $node, $element_name, $k );

            # don't create the key if $v is undef
            if (defined $v or $force_write) {
                push @res , $k, $v;
            }
        } ;

        if (@res) {
            # use preserved mapping even for non-ordered hash, because
            # keys sorted. Using plain hash leads to random keys order
            # which is inconvenient for tests.
            $$data_ref = $yp->preserved_mapping({});
            $data_ref->$*->%* = @res;
        }
    };

    my $ordered_hash_element_cb = $ordered_hash_as_list_of_hashes ?
        $ordered_list_of_hash_element_cb : $yamp_pp_hash_element_cb;

    my $hash_element_cb = sub ($scanner, $data_ref, $node, $element_name, @keys) {
        my $force_write = $node->fetch_element($element_name)->write_empty_value;

        # resume exploration but pass a ref on $data_ref hash element
        # instead of data_ref
        my $h = $yp->preserved_mapping({});
        foreach my $k (@keys) {
            my $v;
            $scanner->scan_hash(\$v, $node, $element_name, $k);

            # don't create the key if $v is undef
            if (defined $v or $force_write) {
                $h->{$k} = $v;
            }
        } ;

        $data_ref->$* = $h if keys $h->%*;
    };

    my $list_element_cb = sub  ($scanner, $data_ref, $node, $element_name, @idx) {
        # resume exploration but pass a ref on $data_ref hash element
        # instead of data_ref
        my @a;
        foreach my $i (@idx) {
            my $v;
            $scanner->scan_hash( \$v, $node, $element_name, $i );
            push @a, $v if defined $v;
        }

        return unless scalar @a;

        my $elt_type = $node->fetch_element($element_name)->get_cargo_type;
        if ($elt_type =~ /node/) {
            $$data_ref = \@a;
            return;
        }

        # use regular YAML flow if any string of the list is more than 10 chars.
        my @len = map {length} @a;
        if ( max(@len) > 10) {
            $$data_ref = \@a;
            return;
        }

        $$data_ref = $yp->preserved_sequence(\@a, style => YAML_FLOW_SEQUENCE_STYLE);
        return;
    };

    my $node_content_cb = sub  ($scanner, $data_ref, $node, @element) {
        my $h = $yp->preserved_mapping({});

        foreach my $e (@element) {
            my $v;
            $scanner->scan_element( \$v, $node, $e );
            $h->{$e} = $v if defined $v;
        }
        $$data_ref = $h if scalar $h->%*;
    };

    my $node_element_cb = sub  ($scanner, $data_ref, $node, $element_name, $key, $next) {

        $scanner->scan_node( $data_ref, $next );
    };

    my @scan_args = (
        check      => delete $args{check}      || 'yes',
        fallback   => 'all',
        list_element_cb       => $list_element_cb,
        check_list_element_cb => $check_list_element_cb,
        hash_element_cb       => $hash_element_cb,
        ordered_hash_element_cb => $ordered_hash_element_cb,
        leaf_cb               => $std_cb,
        node_element_cb       => $node_element_cb,
        node_content_cb       => $node_content_cb,
    );

    my @left = keys %args;
    croak "DumpAsYaml: unknown parameter:@left" if @left;

    # perform the scan
    my $view_scanner = Config::Model::ObjTreeScanner->new(@scan_args);

    my $obj_type = $dump_node->get_type;
    my $result = "---\n";
    my $p = $dump_node->parent;
    my $e = $dump_node->element_name;
    my $i = $dump_node->index_value;    # defined only for hash and list

    if ( $obj_type =~ /node/ ) {
        $view_scanner->scan_node( \$result, $dump_node );
    }
    elsif ( defined $i ) {
        $view_scanner->scan_hash( \$result, $p, $e, $i );
    }
    elsif ($obj_type eq 'list'
        or $obj_type eq 'hash'
        or $obj_type eq 'leaf'
        or $obj_type eq 'check_list' ) {
        $view_scanner->scan_element( \$result, $p, $e );
    }
    else {
        croak "dump_as_yaml: unexpected type: $obj_type";
    }

    return $result;
}

sub dump_as_yaml($self, %args) {
    my $yp = YAML::PP->new(
        preserve => PRESERVE_ORDER | PRESERVE_SCALAR_STYLE | PRESERVE_FLOW_STYLE,
        boolean => 'boolean',
    );
    my $result = $self->dump_as_yaml_pp(%args);
    return $yp->dump_string($result);
}

1;

# ABSTRACT: Dump configuration content as a yaml structure

__END__

=head1 SYNOPSIS

 use Config::Model ;

 # define configuration tree object
 my $model = Config::Model->new ;
 $model ->create_config_class (
    name => "MyClass",
    element => [
      {
        name => 'foo',
        type => 'leaf',
        value_type => 'string',
      },
      {
        name => 'bar',
        alias => 'foo',
      },
      {
        name => 'baz',
        type => 'hash',
        index_type => 'string',
        cargo => {
          type => 'leaf',
          value_type => 'string',
        },
      },
    ],
 ) ;

 my $inst = $model->instance(root_class_name => 'MyClass' );

 my $root = $inst->config_root ;

 # put some data in config tree the hard way
 $root->fetch_element('foo')->store('yada') ;
 $root->fetch_element('bar')->store('bla bla') ;
 $root->fetch_element('baz')->fetch_with_id('en')->store('hello') ;

 # put more data the easy way
 my $steps = 'baz:fr=bonjour baz:hr="dobar dan"';
 $root->load( steps => $steps ) ;

 print $root->dump_as_yaml;
 # ---
 # foo: yada
 # bar: bla bla
 # baz:
 #   en: hello
 #   fr: bonjour
 #   hr: dobar dan

=head1 DESCRIPTION

This module is used directly by L<Config::Model::Node> to dump the content
of a configuration tree in YAML.

Note that
L<CheckList|Config::Model::CheckList> content is stored in a list.

Note that undefined values are skipped for list element. I.e. if a
list element contains C<('a',undef,'b')>, the YAML list then contains
C<'a','b'>.

=head1 Dumping ordered hash

Dumping an ordered hash in YAML is a bit of a mess. YAML standard
does not guarantee to preserve hash key order. So some tricks must be
used to dump an ordered hash in YAML.

First, the "preserve" feature of L<YAML::PP> can be used, so the key
are written in YAML in the order stored in the ordered hash. This
requires to use also L<YAML::PP> to read the YAML file to preserve the
hash order. But this may not be portable.

Another trick is to convert the ordered hash in a list of hash when
C<ordered_hash_as_list_of_hashes> parameter is true. For instance, the
ordered hash

 { foo => v1, bar => v2 }

can be converted in:

 ---
 - name: foo  # hash key
   value: v1  # hash value
 - name: bar
   value: v2

Another issue, arises for ordered hash of node. Lets start from this
example written with a L<Config::Model::Loader> string:

 ordered_hash_of_node:z aa2=foo_x -
 ordered_hash_of_node:y aa2=foo_y ab2=bar_y -

A YAML dump with the same technique as above would yield:

  ordered_hash_of_node:
  - name: z       # hash key
    value:        # another hash to contain the node attribute values
      aa2: foo_x
  - name: y
    value:
      aa2: foo_y
      ab2: bar_y

which may be confusing due to additional hash level.

So the YAML dump is done merging the content of the node in the first
hash level:

  ordered_hash_of_node:
  - name: z      # hash key
    aa2: foo_x   # node attribute
  - name: y      # hash key
    aa2: foo_y   # node attribute
    ab2: bar_y   # another node attribute

The parameter C<ordered_hash_key_name> parameter can be used to
avoid a collision between a node attribute and the hash key.

For instance, calling

  $node->dump_as_yaml(
     ordered_hash_as_list_of_hashes => 1,
     ordered_hash_key_name => "my_unique_key"
  );

would yield:

  ordered_hash_of_node:
  - my_unique_key: z
    aa2: foo_x
  - my_unique_key: y
    aa2: foo_y
    ab2: bar_y

=head1 CONSTRUCTOR

=head2 new

No parameter. The constructor should be used only by
L<Config::Model::Node>.

=head1 Methods

=head2 dump_as_yaml

Return a YAML string.

Parameters are:

=over

=item node

Reference to a L<Config::Model::Node> object. Mandatory

=item mode

Specify how to dump the configuration tree content, i.e. whether to
fetch default, custom, etc values. See L<Config::Model::Value/fetch> for
details on C<mode>.

=item ordered_hash_as_list_of_hashes

Boolean. Dump ordered hash as list of hashes. See L</Dumping ordered
hash> for details. Default is C<false>

=item ordered_hash_key_name

Key name to use when inserting original hash key in dumped hash
value. Default in C<name>.

For instance, if the original hash contains:

 { foo => v1, bar => v2 }

The original hash is dumped in this list of hashes:

 ---
 - name: foo  # hash key
   value: v1  # hash value
 - name: bar
   value: v2

=back

=head2 dump_as_yaml_pp

Returns a Perl data structure where hash ref and scalar are tied to
L<YAML::PP> object with preserve attributes. Takes the same parameters
as L</"dump_as_yaml">.

=head1 Methods

=head1 AUTHOR

Dominique Dumont, (ddumont at cpan dot org)

=head1 SEE ALSO

L<Config::Model>,L<Config::Model::Node>,L<Config::Model::ObjTreeScanner>, L<YAML::PP>

=cut
