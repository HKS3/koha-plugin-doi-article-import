use Modern::Perl;

use Cwd qw(abs_path);
use FindBin qw($Bin);
use lib abs_path("$Bin/..");
use Test::More;
use Test::MockModule;
use Test::MockObject;

use Koha::Plugin::HKS3::DoiArticleImport;

my $plugin = bless {}, 'Koha::Plugin::HKS3::DoiArticleImport';
my $matches = [ { biblionumber => 123, title => 'Test article' } ];
my $calls = 0;
my $dbh = Test::MockObject->new;
$dbh->mock(
    selectall_arrayref => sub {
        my ( $self, $sql, $options, @values ) = @_;
        $calls++;
        like( $sql, qr/FROM nm2db_v_record/, 'uses normalized MARC values' );
        unlike( $sql, qr/biblio_metadata|LIKE/i, 'does not scan MARCXML or match DOI prefixes' );
        like( $sql, qr/WHERE value = \?\s+OR value = \?/, 'uses exact value comparison' );
        is_deeply( \@values, [ '10.9999/test', 'https://doi.org/10.9999/test' ], 'binds normalized DOI and URL without wildcards' );
        return $matches;
    }
);
my $context = Test::MockModule->new('C4::Context');
$context->mock( dbh => sub { return $dbh } );

is_deeply( $plugin->find_existing_doi_biblios('https://doi.org/10.9999/TEST'), $matches, 'returns duplicate records' );
is_deeply( $plugin->find_existing_doi_biblios(q{}), [], 'empty DOI has no matches' );
is( $calls, 1, 'empty DOI does not query the database' );

done_testing();
