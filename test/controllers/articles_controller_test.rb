require "test_helper"

class ArticlesControllerTest < ActionDispatch::IntegrationTest
  UUID = /\h{8}-\h{4}-\h{4}-\h{4}-\h{12}/

  setup do
    @tmp = Dir.mktmpdir
    @root = AttachmentUploader.root
    AttachmentUploader.root = @tmp
    sign_in users(:adminOne)
  end

  teardown do
    AttachmentUploader.root = @root
    FileUtils.rm_rf(@tmp)
  end

  def upload(name)
    Rack::Test::UploadedFile.new(StringIO.new(name), 'text/plain', original_filename: name)
  end

  def create_article(*names)
    post articles_path, params: { article: {
      title: 'T', content: 'C', category: 0, public: true,
      attachments_attributes: names.each_with_index.to_h { |n, i| [i.to_s, { path: upload(n) }] }
    } }
    Article.order(:id).last.tap { |article| assert_redirected_to article_path(article) }
  end

  test "new attachments get an unguessable name and pages show the original one" do
    {
      'notes.pdf' => /\Anotes-#{UUID}\.pdf\z/,
      'a.tar.gz' => /\Aa\.tar-#{UUID}\.gz\z/,
      'README' => /\AREADME-#{UUID}\z/,
      '講義.pdf' => /\A講義-#{UUID}\.pdf\z/,
      "x-#{SecureRandom.uuid}.txt" => /\Ax-#{UUID}-#{UUID}\.txt\z/,
    }.each do |name, pattern|
      attachment = create_article(name).attachments.first
      assert_match pattern, attachment.path_identifier
      assert_equal name, attachment.original_name
      assert_equal name.b, File.binread(attachment.path.path)
      assert_equal attachment.path_identifier, File.basename(attachment.path.path)

      get article_path(attachment.article)
      assert_select "a[href=?]", attachment.path.to_s, text: /\A#{Regexp.escape(name)} \(/
      get edit_article_path(attachment.article)
      assert_select "input[disabled][value=?]", name
    end
  end
end
