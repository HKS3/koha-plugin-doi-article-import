use Modern::Perl;

use Cwd qw(abs_path);
use FindBin qw($Bin);
use lib abs_path("$Bin/..");
use Test::More;
use Test::MockModule;

use_ok('Koha::Plugin::HKS3::DoiArticleImport');

my $plugins = Test::MockModule->new('Koha::Plugins');
$plugins->mock( 'get_enabled_plugins', sub { return () } );

my $work = {
    DOI    => 'https://doi.org/10.37307/J.2363-9768.2026.02.03',
    author => [
        { given => 'Uwe',  family => 'Hennig' },
        { given => 'Anna', family => 'Beispiel' },
    ],
    title              => ['Aktuelles'],
    subtitle           => ['Untertitel'],
    issued             => { 'date-parts' => [ [2026, 2, 1] ] },
    'container-title'  => ['Die Rentenversicherung'],
    volume             => '81',
    issue              => '2',
    page               => '101-108',
    abstract           => '<jats:p>Abstract text &amp; details.</jats:p>',
    ISSN               => ['2363-9768'],
    language           => 'de',
    type               => 'journal-article',
};

my $article = Koha::Plugin::HKS3::DoiArticleImport::crossref_work_to_article($work);
is( $article->{doi}, '10.37307/j.2363-9768.2026.02.03', 'normalizes DOI' );
is( $article->{doi_url}, 'https://doi.org/10.37307/j.2363-9768.2026.02.03', 'builds DOI URL' );
is_deeply( $article->{missing_required}, [], 'sample contains all required issue fields' );

my $plugin = bless {}, 'Koha::Plugin::HKS3::DoiArticleImport';
my $record = $plugin->build_article_record( $article, itemtype => 'AR' );

is( $record->field('007')->data, 'tu', 'sets article material default independently of framework defaults' );
my @material_fields = $record->field('007');
is( scalar @material_fields, 1, 'creates exactly one 007' );
is( $record->field('040')->subfield('c'), 'DOI import', 'sets DOI import provenance in 040$c' );
ok( !defined $record->field('040')->subfield('a'), 'does not invent an original cataloging agency' );
ok( !$record->field('952'), 'does not create items or set their libraries' );
is( $record->field('041')->subfield('a'), 'ger', 'maps language' );
is( $record->field('024')->subfield('a'), '10.37307/j.2363-9768.2026.02.03', 'maps DOI identifier' );
is( $record->field('024')->subfield('2'), 'doi', 'marks DOI identifier source' );
is( $record->field('856')->subfield('u'), 'https://doi.org/10.37307/j.2363-9768.2026.02.03', 'maps DOI URL' );
ok( !defined $record->field('856')->subfield('g'), 'keeps DOI identifier in 024 rather than 856$g' );
is( $record->field('856')->subfield('y'), 'DOI', 'sets DOI link text in 856$y' );
is( $record->field('100')->subfield('a'), 'Hennig, Uwe', 'maps first author' );
is( $record->field('700')->subfield('a'), 'Beispiel, Anna', 'maps further author' );
is( $record->field('245')->indicator(1), '1', 'sets title main-entry indicator when author exists' );
is( $record->field('245')->subfield('a'), 'Aktuelles :', 'maps title' );
is( $record->field('245')->subfield('b'), 'Untertitel /', 'maps subtitle' );
is( $record->field('245')->subfield('c'), 'Uwe Hennig; Anna Beispiel', 'maps statement of responsibility' );
is( $record->field('264')->subfield('c'), '2026', 'maps publication year to 264$c' );
is( $record->field('264')->indicator(2), '1', 'marks publication rather than copyright' );
ok( !$record->field('260'), 'does not create legacy publication field' );
is( $record->field('520')->subfield('a'), 'Abstract text & details.', 'maps and cleans abstract' );
is( $record->field('773')->subfield('t'), 'Die Rentenversicherung', 'maps journal title' );
is( $record->field('773')->subfield('g'), 'Jg. 81, 2026, Nr. 2, S. 101-108', 'maps host enumeration' );
is( $record->field('773')->subfield('x'), '2363-9768', 'maps ISSN' );
is( $record->field('655')->subfield('a'), 'Aufsatz', 'marks article genre' );
is( $record->field('942')->subfield('c'), 'AR', 'maps configured item type' );
my $other_type = $plugin->build_article_record( $article, itemtype => 'BK' );
is( $other_type->subfield('942', 'c'), 'BK', 'maps an alternative selected item type' );

my $marcxml = Koha::Plugin::HKS3::DoiArticleImport::record_to_marcxml($record);
like( $marcxml, qr/<datafield tag="773"/, 'renders MARCXML with host field' );
like( $marcxml, qr/<datafield tag="520"/, 'renders MARCXML with abstract field' );
like( $marcxml, qr/<datafield tag="264" ind1=" " ind2="1">/, 'exports the publication role' );
unlike( $marcxml, qr/<datafield tag="260"/, 'export has no legacy publication field' );
like( $marcxml, qr{<datafield tag="040"[^>]*>\s*<subfield code="c">DOI import</subfield>\s*</datafield>}, 'MARCXML exports DOI import in 040$c without 040$a' );

my $without_year = $plugin->build_article_record( { %$article, year => undef }, itemtype => 'AR' );
ok( !$without_year->field('264'), 'missing publication year is not invented' );
is( $without_year->field('007')->data, 'tu', 'material default does not depend on publication date' );
is( $without_year->subfield('040', 'c'), 'DOI import', 'agency default does not depend on publication date' );

done_testing();
