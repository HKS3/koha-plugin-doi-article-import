use Modern::Perl;

use Cwd qw(abs_path);
use FindBin qw($Bin);
use lib abs_path("$Bin/..");
use Test::More;
use Test::MockModule;
use CGI;

use Koha::Plugin::HKS3::DoiArticleImport;

my $plugin = Koha::Plugin::HKS3::DoiArticleImport->new( { enable_plugins => 1 } );
ok( $plugin, 'creates plugin object' );

my $frameworks = [ { frameworkcode => q{}, frameworktext => 'Default' } ];
my $itemtypes = [
    { itemtype => 'AR', description => 'Article' },
    { itemtype => 'BK', description => 'Book & monograph' },
    { itemtype => 'AB', description => 'Essay' },
];

my $tool = $plugin->get_template( { file => 'tool.tt' } );
$tool->param(
    plugin_class         => 'Koha::Plugin::HKS3::DoiArticleImport',
    errors               => [],
    warnings             => [],
    frameworks           => $frameworks,
    itemtypes            => $itemtypes,
    configured_email     => 'catalog@example.org',
    has_configured_email => 1,
    confirm_duplicate    => 0,
    doi                  => q{},
    frameworkcode        => q{},
    itemtype             => 'AR',
    article              => {
        doi           => '10.9999/template-test',
        authors       => [],
        title         => 'Template test',
        subtitle      => q{},
        year          => '2026',
        journal_title => 'Test journal',
        volume        => '1',
        issue         => '1',
        pages         => '1-2',
        abstract      => q{},
        issn          => q{},
    },
    marcxml              => '<record />',
    duplicates           => [],
    can_create           => 1,
    created_biblionumber => undef,
);
my $tool_output = $tool->output;
like( $tool_output, qr/DOI Article Import/, 'renders tool template' );
like( $tool_output, qr/name="csrf_token"/, 'tool forms include CSRF token' );
like( $tool_output, qr/name="op" value="cud-preview"/, 'preview form uses CUD op' );
like( $tool_output, qr/name="op" value="cud-create"/, 'create form uses CUD op' );
like( $tool_output, qr/<label for="itemtype"[^>]*>Item type<\/label>/, 'item type label' );
like( $tool_output, qr/<select id="itemtype" name="itemtype" required="required">/, 'required item type selector' );
like( $tool_output, qr/<option value="AR"\s+selected="selected">Article \(AR\)<\/option>/, 'article is preselected' );
like( $tool_output, qr/<option value="BK"\s*>Book &amp; monograph \(BK\)<\/option>/, 'lists another item type and escapes its description' );

my $configure = $plugin->get_template( { file => 'configure.tt' } );
$configure->param(
    plugin_class          => 'Koha::Plugin::HKS3::DoiArticleImport',
    config                => { crossref_email_address => q{}, frameworkcode => q{}, itemtype => 'AR' },
    crossref_plugin_email => q{},
    frameworks            => $frameworks,
    itemtypes             => $itemtypes,
    errors                => [],
);
my $configure_output = $configure->output;
like( $configure_output, qr/Configure DOI Article Import/, 'renders configure template' );
like( $configure_output, qr/name="csrf_token"/, 'configure form includes CSRF token' );
like( $configure_output, qr/name="op" value="cud-save"/, 'configure form uses CUD op' );
like( $configure_output, qr/<label for="itemtype"[^>]*>Default item type<\/label>/, 'default item type label' );
like( $configure_output, qr/<select id="itemtype" name="itemtype" required="required">/, 'configuration uses item type selector' );
like( $configure_output, qr/<option value="AR"\s+selected="selected">Article \(AR\)<\/option>/, 'configured default selected' );

my $mock = Test::MockModule->new('Koha::Plugin::HKS3::DoiArticleImport');
$mock->mock( '_itemtypes', sub { $itemtypes } );
$mock->mock( '_frameworks', sub { $frameworks } );
$mock->mock( '_config', sub { { itemtype => 'AR', frameworkcode => q{} } } );
$mock->mock( '_crossref_email', sub { 'catalog@example.org' } );
$mock->mock( '_crossref_plugin_email', sub { q{} } );
$mock->mock( 'output_html', sub { $_[1] } );
$mock->mock( 'fetch_crossref_work', sub { die 'Unexpected DOI lookup' } );
$mock->mock( 'store_data', sub { die 'Unexpected configuration write' } );

$plugin->{cgi} = CGI->new('op=cud-preview&doi=10.9999/test&itemtype=UNKNOWN');
my $invalid_preview = $plugin->tool;
like( $invalid_preview, qr/Please select a valid item type\./, 'invalid preview item type rejected before DOI lookup' );
unlike( $invalid_preview, qr/Unexpected DOI lookup/, 'invalid preview skips Crossref' );

$plugin->{cgi} = CGI->new('op=cud-create&doi=10.9999/test&itemtype=UNKNOWN');
like( $plugin->tool, qr/Please select a valid item type\./, 'invalid create item type rejected' );

$mock->mock( 'fetch_crossref_work', sub { { DOI => '10.9999/test', title => ['Example article'] } } );
$mock->mock( 'find_existing_doi_biblios', sub { [] } );
$mock->mock( '_current_user_can_create_biblio', sub { 1 } );
$plugin->{cgi} = CGI->new('op=cud-preview&doi=10.9999/test&itemtype=BK');
my $selected_preview = $plugin->tool;
like( $selected_preview, qr/<option value="BK"\s+selected="selected">/, 'preview retains chosen item type' );
like( $selected_preview, qr/<input type="hidden" name="itemtype" value="BK"/, 'create action retains preview item type' );

$plugin->{cgi} = CGI->new('op=cud-save&save=1&itemtype=UNKNOWN');
like( $plugin->configure, qr/Please select a valid item type\./, 'invalid default rejected without saving' );

is( Koha::Plugin::HKS3::DoiArticleImport::_default_itemtype( 'AB', $itemtypes ), 'AB', 'preserves existing valid configured default' );
is( Koha::Plugin::HKS3::DoiArticleImport::_default_itemtype( 'UNKNOWN', $itemtypes ), 'AR', 'falls back to available article type' );
is( Koha::Plugin::HKS3::DoiArticleImport::_default_itemtype( 'AR', [ $itemtypes->[1] ] ), q{}, 'requires explicit choice when article type is unavailable' );

is(
    $plugin->intranet_js( { page => '/cgi-bin/koha/mainpage.pl' } ),
    q{},
    'does not inject toolbar link outside cataloging'
);

for my $page (qw(/cgi-bin/koha/cataloguing/cataloging-home.pl /cgi-bin/koha/cataloguing/addbooks.pl)) {
    my $js = $plugin->intranet_js( { page => $page } );
    like( $js, qr/doi-article-import-toolbar/, "injects toolbar link on $page" );
    like( $js, qr/Import article by DOI/, "toolbar link label is present on $page" );
    like(
        $js,
        qr{/cgi-bin/koha/plugins/run\.pl\?class=Koha%3A%3APlugin%3A%3AHKS3%3A%3ADoiArticleImport&method=tool},
        "toolbar link target is the plugin tool on $page"
    );
}

done_testing();
