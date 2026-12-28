use warnings;

use Test::More;
use Test::Memory::Cycle;
use Config::Model;
use Config::Model::Value;
use Config::Model::Tester::Setup qw/init_test/;
use Data::Dumper;
use Test::Log::Log4perl;
use Test::Differences;

use strict;
use v5.20;

Test::Log::Log4perl->ignore_priority("info");

my ($model, $trace) = init_test();

$model->create_config_class(
    name => "Master",

    element => [
        test_remove_with_undef => {
            type => 'hash',
            index_type => 'string',
            cargo => {
                type => 'leaf',
                value_type => 'uniline',
                warn_if_match => {
                    'foo' => {
                        'msg' => 'do not like foo',
                        'fix' => '$_ = undef'
                    }
                }
            }
        },
        test_remove_from_container => {
            type => 'hash',
            index_type => 'string',
            cargo => {
                type => 'leaf',
                value_type => 'uniline',
                warn_if_match => {
                    'foo' => {
                        'msg' => 'do not like foo',
                        'fix' => '$self->remove_from_container'
                    }
                }
            }
        }
    ]
);

my $inst = $model->instance(
    root_class_name => 'Master',
    instance_name   => 'test1'
);
ok( $inst, "created dummy instance" );

my $root = $inst->config_root;

subtest "test remove with undef assignment" => sub {
    my $hash = $root->fetch_element('test_remove_with_undef');
    $hash->load_data({qw/k1 bar k2 foo k3 baz/});
    $root->apply_fixes;
    is($hash->fetch_size, 3, "element is undef, not removed, size unchanged");
    is($hash->fetch_with_id('k2')->fetch, undef, "element is undef, not removed");
};

subtest "test remove with remove_from_container function" => sub {
    my $hash = $root->fetch_element('test_remove_from_container');
    $hash->load_data({qw/k1 bar k2 foo k3 baz/});
    $root->apply_fixes;
    say $root->dump_tree if $trace;
    is($hash->fetch_size, 2, "element is removed, size changed");
    is($hash->fetch_with_id('k3')->fetch, 'baz', "next element value");
};

memory_cycle_ok($model, "memory cycle");

done_testing;
