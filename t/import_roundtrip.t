use Modern::Perl;

use Cwd qw(abs_path);
use FindBin qw($Bin);
use lib abs_path("$Bin/..");
use Test::More;

BEGIN {
    plan skip_all => 'set DOI_ARTICLE_IMPORT_TEST_KOHA=1 only in approved local KTD'
        unless $ENV{DOI_ARTICLE_IMPORT_TEST_KOHA};
}

use Test::MockModule;
use t::lib::Mocks;
use C4::Biblio qw(AddBiblio);
use C4::Context;
use Koha::Biblios;
use Koha::Database;
use Koha::Plugins;
use Koha::SearchEngine::Indexer;
use Koha::Plugin::HKS3::DoiArticleImport;

my $plugins = Test::MockModule->new('Koha::Plugins');
$plugins->mock( 'call', sub { return () } );
$plugins->mock( 'get_enabled_plugins', sub { return () } );
my $indexer = Test::MockModule->new('Koha::SearchEngine::Indexer');
$indexer->mock( 'index_records', sub { die 'unexpected index update in roundtrip test' } );
t::lib::Mocks::mock_preference( 'autoControlNumber', 'OFF' );
t::lib::Mocks::mock_preference( 'CataloguingLog', 0 );
t::lib::Mocks::mock_preference( 'OAI-PMH:AutoUpdateSets', 0 );

die 'local KTD tests only'
    unless C4::Context->dbh->selectrow_array('SELECT DATABASE()') eq 'koha_kohadev';

my $schema = Koha::Database->new->schema;
$schema->storage->txn_begin;
my $transaction_open = 1;
END {
    if ($transaction_open) {
        eval { $schema->storage->txn_rollback };
    }
}

my $article = {
    doi              => '10.9999/doi-article-import-test',
    doi_url          => 'https://doi.org/10.9999/doi-article-import-test',
    authors          => [ { marc_name => 'Testauthor, Tina', display_name => 'Tina Testauthor' } ],
    author_statement => 'Tina Testauthor',
    title            => 'DOI article import test',
    subtitle         => 'Roundtrip',
    year             => '2026',
    journal_title    => 'Test Journal',
    volume           => '12',
    issue            => '3',
    pages            => '44-55',
    abstract         => 'Roundtrip abstract',
    issn             => '1234-5678',
    language         => 'ger',
    enumeration      => 'Jg. 12, 2026, Nr. 3, S. 44-55',
};

my $plugin = bless {}, 'Koha::Plugin::HKS3::DoiArticleImport';
my $record = $plugin->build_article_record( $article, itemtype => 'AR' );

my ($biblionumber) = AddBiblio( $record, q{}, { skip_record_index => 1, disable_autolink => 1 } );
ok( $biblionumber, 'creates Koha biblio through AddBiblio' );

SKIP: {
    skip 'AddBiblio failed', 11 unless $biblionumber;

    my $dbh = C4::Context->dbh;
    my $metadata = $dbh->selectrow_hashref(
        'SELECT metadata FROM biblio_metadata WHERE biblionumber = ?',
        undef,
        $biblionumber,
    );
    ok( $metadata && $metadata->{metadata}, 'stores biblio_metadata' );
    like( $metadata->{metadata}, qr/10\.9999\/doi-article-import-test/, 'stores DOI in metadata' );
    like( $metadata->{metadata}, qr/Test Journal/, 'stores host journal in metadata' );
    my $stored_biblio = Koha::Biblios->find($biblionumber);
    my $stored = $stored_biblio->metadata->record;
    is( $stored->subfield('264', 'c'), '2026', 'retains publication year after Koha import' );
    is( $stored->field('264')->indicator(2), '1', 'retains publication role after Koha import' );
    ok( !$stored->field('260'), 'Koha import does not recreate legacy 260' );
    is( $stored_biblio->copyrightdate, '2026', 'publication year remains mapped to the historical Koha date column' );
    is( $stored->field('007')->data, 'tu', 'retains 007 default after Koha import' );
    is( $stored->subfield('040', 'c'), 'DOI import', 'retains DOI import provenance in 040$c after Koha import' );
    ok( !defined $stored->subfield('040', 'a'), 'Koha import does not invent 040$a' );
    is( $stored_biblio->items->count, 0, 'Koha import does not create items' );
}

$schema->storage->txn_rollback;
$transaction_open = 0;
ok( !$biblionumber || !Koha::Biblios->find($biblionumber), 'test record was rolled back' );

done_testing();
