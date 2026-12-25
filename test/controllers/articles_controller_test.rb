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

  test "blank era means the current year" do
    { nil => Time.now.year, "" => Time.now.year, "2001" => 2001 }.each do |param, era|
      post articles_path, params: { era: param, article: { title: 'T', content: 'C', category: 0, public: true } }
      assert_equal era, Article.order(:id).last.era
    end
  end

  test "article without a title can be edited" do
    article = create_article
    article.update_column(:title, nil)
    get edit_article_path(article)
    assert_response :success
  end

  test "article page lists only attachments that have a file" do
    article = create_article('a.txt', 'missing.txt')
    stored, missing = article.attachments.to_a
    File.delete(missing.path.path)
    article.attachments.create!

    get article_path(article)
    assert_response :success
    assert_select "a[href*='/uploads/attachment/']", 1
    assert_select "a[href=?]", stored.path.to_s

    article.attachments.where.not(id: missing.id).destroy_all
    get article_path(article)
    assert_select "strong", text: /Attachments/, count: 0
  end

  test "long attachment names are shortened to fit the file system" do
    {
      "#{'a' * 300}.pdf" => "#{'a' * 214}.pdf",
      "#{'a' * 215}.pdf" => "#{'a' * 214}.pdf",
      "a#{'講' * 80}.pdf" => "a#{'講' * 71}.pdf",
      "1.#{'義' * 100}" => "1.#{'義' * 72}",
    }.each do |name, shortened|
      attachment = create_article(name).attachments.first
      assert_equal shortened, attachment.original_name
      assert_operator attachment.path_identifier.bytesize, :<=, 255
      assert_equal File.extname(shortened), File.extname(attachment.path_identifier)
      assert_equal name.b, File.binread(attachment.path.path)
    end
  end

  test "malformed years do not raise" do
    ['abc', '-1', '9' * 40, ['2026'], { a: '2026' }].each do |era|
      get articles_path, params: { era: }
      assert_response :success
    end
  end
end
