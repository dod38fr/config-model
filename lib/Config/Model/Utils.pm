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
