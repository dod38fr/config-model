# -*- cperl -*-

use ExtUtils::testlib;
use Test::More;
use Test::Differences;
use Test::Memory::Cycle;
use Test::Log::Log4perl;
use Config::Model;
use Config::Model::Tester::Setup qw/init_test/;

use warnings;
use strict;
use lib "t/lib";
use boolean;

my $dump_model_file = 'dump_load_model.yml';

Test::Log::Log4perl->ignore_priority("info");

my ($model, $trace) = init_test();

my $inst = $model->instance(
    root_class_name => 'Master',
    model_file      => $dump_model_file,
    instance_name   => 'test1'
);
ok( $inst, "created dummy instance" );

my $root = $inst->config_root;
ok( $root, "Config root created" );

subtest "dump list" => sub {
    {
        ok( $root->load(step => 'lista:=a,b,c,d'), "set up short list data");
        my $yaml_str = $root->dump_as_yaml(mode => 'custom');
        my $expect = <<EOL;
---
lista: [a, b, c, d]
EOL

        note("plain yaml dump:\n$yaml_str") if $trace;
        eq_or_diff( $yaml_str, $expect, "check short list yaml dump" );
        $root->load('lista:.clear');
    }
    {
        my @expect = map {"a very long sentence about '$_'"; } qw/foo bar baz joe/;
        $root->fetch_element('lista')->store_set(@expect);

        my $yaml_str = $root->dump_as_yaml(mode => 'custom');
        my $expect = "---\nlista:\n- ". join("\n- ", @expect)."\n";

        note("plain yaml dump:\n$yaml_str") if $trace;
        eq_or_diff( $yaml_str, $expect, "check long list yaml dump" );
        $root->load('lista:.clear');
    }
};

subtest "dump check list" => sub {
    {
        ok( $root->load(step => 'alpha_check_list=A,B,C,D'), "set up check list data");
        my $yaml_str = $root->dump_as_yaml(mode => 'custom');
        my $expect = <<EOL;
---
alpha_check_list: [A, B, C, D]
EOL

        note("plain yaml dump:\n$yaml_str") if $trace;
        eq_or_diff( $yaml_str, $expect, "check short list yaml dump" );
        $root->load('alpha_check_list~');
    }
};

subtest "dump ordered_hash of value" => sub {
    {
        my $step = '
ordered_hash:z=1
ordered_hash:y=2
ordered_hash:x=3
';

        $step =~ s/\n/ /g;

        ok( $root->load( step => $step ), "set up ordered_hash data" );
    }

    {
        my $yaml_str = $root->dump_as_yaml(mode => 'custom');

        my $expect = <<EOL;
---
ordered_hash:
  z: '1'
  y: '2'
  x: '3'
EOL

        note("plain yaml dump:\n$yaml_str") if $trace;
        eq_or_diff( $yaml_str, $expect, "check plain yaml dump" );
    }

    {
        my $yaml_str = $root->dump_as_yaml(
            mode => 'custom',
            ordered_hash_as_list_of_hashes => 1,
        );

        my $expect = <<EOL;
---
ordered_hash:
- name: z
  value: '1'
- name: y
  value: '2'
- name: x
  value: '3'
EOL

        note("list_of_hash yaml dump:\n$yaml_str") if $trace;
        eq_or_diff( $yaml_str, $expect, "check list_of_hash yaml dump indexed by name" );
    }

    {
        my $yaml_str = $root->dump_as_yaml(
            mode => 'custom',
            ordered_hash_as_list_of_hashes => 1,
            ordered_hash_key_name => "key"
        );

        my $expect = <<EOL;
---
ordered_hash:
- key: z
  value: '1'
- key: y
  value: '2'
- key: x
  value: '3'
EOL

        note("yaml dump:\n$yaml_str") if $trace;
        eq_or_diff( $yaml_str, $expect, "check list_of_hash yaml dump indexed by key" );
    }
    $root->load("ordered_hash:.clear");
};


subtest "dump ordered_hash_of_node" => sub {
    {
        my $step = '
ordered_hash_of_node:z aa2=foo_x -
ordered_hash_of_node:y aa2=foo_y ab2=bar_y -
';

        $step =~ s/\n/ /g;

        ok( $root->load( step => $step ), "set up ordered_hash_of_node data in tree" );
    }


    {
        my $yaml_str = $root->dump_as_yaml(
            mode => 'custom',
            ordered_hash_as_list_of_hashes => 1,
            ordered_hash_key_name => "key"
        );

        my $expect = <<EOL;
---
ordered_hash_of_node:
- key: z
  aa2: foo_x
- key: y
  aa2: foo_y
  ab2: bar_y
EOL

        note("yaml dump:\n$yaml_str") if $trace;
        eq_or_diff( $yaml_str, $expect, "check list_of_hash dump of ordered hash of node" );
    }

    $root->load("ordered_hash_of_node:.clear");
};

subtest "add fixture" => sub {
    my $step = '
std_id:ab X=Bv -
std_id:bc X=Av -
bool_list=0,1
tree_macro=mXY
another_string="toto\ntata"
hash_a:toto=toto_value
hash_a:titi=titi_value
ordered_hash:z=1
ordered_hash:y=2
ordered_hash:x=3
lista=a,b,c,d
listb=bb
olist:0 X=Av -
olist:1 X=Bv -
my_check_list=toto my_reference="titi"
warp warp2 aa2="foo bar"
';

    $step =~ s/\n/ /g;

    note("steps are $step") if $trace;
    ok( $root->load( step => $step ), "set up data in tree" );
};

my $yaml_str;
my $cml_dump;
subtest "yaml dump" => sub {
    $yaml_str = $root->dump_as_yaml(mode => 'custom');

    my $expect = <<EOL;
---
std_id:
  ab:
    X: Bv
  bc:
    X: Av
lista: [a, b, c, d]
listb: [bb]
hash_a:
  titi: titi_value
  toto: toto_value
ordered_hash:
  z: '1'
  y: '2'
  x: '3'
olist:
- X: Av
- X: Bv
bool_list: [false, true]
tree_macro: mXY
warp:
  warp2:
    aa2: foo bar
another_string: |-
  toto
  tata
my_check_list: [toto]
my_reference: titi
EOL

    note("yaml dump:\n$yaml_str") if $trace;
    #use Data::Dumper; print Dumper $yaml_str ;

    eq_or_diff( $yaml_str, $expect, "check yaml dump" );

    $cml_dump = $root->dump_tree;
};

subtest "load from yaml string" => sub {
    my $inst = $model->instance(
        root_class_name => 'Master',
        instance_name   => 'test2'
    );
    ok( $inst, "created 2nd dummy instance" );

    my $root2 = $inst->config_root;
    ok( $root2, "Config root2  created" );

    $root2->load_yaml($yaml_str);

    ok( 1, "loaded YAML data structure in 2nd instance" );

    my $cml_dump2 = $root2->dump_tree;

    eq_or_diff( $cml_dump2, $cml_dump,
                "check that dump of 2nd tree is identical to dump of the first tree" );
};

memory_cycle_ok($model, "memory cycles");

done_testing;
