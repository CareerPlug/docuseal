# frozen_string_literal: true

RSpec.describe 'Template Builder' do
  let(:account) { create(:account) }
  let(:author) { create(:user, account:) }
  let(:template) { create(:template, account:, author:, attachment_count: 3, except_field_types: %w[phone payment]) }

  before do
    sign_in(author)
  end

  context 'when manage template documents' do
    before do
      visit edit_template_path(template)
    end

    it 'replaces the document' do
      doc = find("div[id='documents_container'] div[data-document-uuid='#{template.schema[1]['attachment_uuid']}'")
      doc.click

      expect do
        doc.find('.replace-document-button').click
        doc.find('.replace-document-button input[type="file"]', visible: false)
           .attach_file(Rails.root.join('spec/fixtures/sample-image.png'))

        page.driver.wait_for_network_idle
      end.to change { template.documents.count }.by(1)

      expect(page).to have_content('sample-image')
      expect(page).to have_css('#upload_success_toast', text: 'Document uploaded successfully')
      expect(page).to have_css('#upload_success_toast[role="status"][aria-live="polite"]')
    end
  end

  context 'when uploading to an empty template' do
    let(:template) { create(:template, account:, author:, attachment_count: 0) }

    before do
      visit edit_template_path(template)
    end

    it 'shows a success toast after the first document upload' do
      expect(page).to have_css('#document_dropzone')

      expect do
        find('#document_dropzone input[type="file"]', visible: false)
          .attach_file(Rails.root.join('spec/fixtures/sample-image.png'))

        page.driver.wait_for_network_idle
      end.to change { template.reload.documents.count }.by(1)

      expect(page).to have_content('sample-image')
      expect(page).to have_css('#upload_success_toast', text: 'Document uploaded successfully')
      expect(page).to have_css('#upload_success_toast[role="status"][aria-live="polite"]')
    end
  end

  context 'when uploading a PDF over the page limit' do
    let(:template) { create(:template, account:, author:, attachment_count: 0) }
    let(:oversize_pdf_path) { Rails.root.join('tmp/oversize-document-130-pages.pdf') }

    before do
      doc = HexaPDF::Document.new
      130.times { doc.pages.add([0, 0, 612, 792]) }
      doc.write(oversize_pdf_path.to_s)

      visit edit_template_path(template)
    end

    after do
      # Drain trailing requests from the heavy page so they can't race the next example's one-shot test login.
      page.driver.wait_for_network_idle
      FileUtils.rm_f(Rails.root.join('tmp/oversize-document-130-pages.pdf'))
    end

    it 'blocks the upload and shows best-practices guidance' do
      expect(page).to have_css('#document_dropzone')

      expect do
        find('#document_dropzone input[type="file"]', visible: false).attach_file(oversize_pdf_path)

        page.driver.wait_for_network_idle
      end.not_to(change { template.reload.documents.count })

      expect(page).to have_css('#page_limit_modal[role="status"][aria-live="polite"]', text: /split/i)
      expect(page).to have_css('#page_limit_modal', text: '120')
    end
  end

  context 'when uploading a PDF under the page limit' do
    let(:template) { create(:template, account:, author:, attachment_count: 0) }

    before do
      visit edit_template_path(template)
    end

    it 'allows the upload without showing the page-limit modal' do
      expect(page).to have_css('#document_dropzone')

      expect do
        find('#document_dropzone input[type="file"]', visible: false)
          .attach_file(Rails.root.join('spec/fixtures/sample-document.pdf'))

        page.driver.wait_for_network_idle
      end.to change { template.reload.documents.count }.by(1)

      expect(page).to have_no_css('#page_limit_modal')
    end
  end

  context 'when uploading an encrypted PDF' do
    let(:template) { create(:template, account:, author:, attachment_count: 0) }
    let(:password) { 'docuseal-spec-password' }
    let(:encrypted_pdf_path) { Rails.root.join('tmp/encrypted-document.pdf') }

    before do
      doc = HexaPDF::Document.new
      doc.pages.add([0, 0, 612, 792])
      doc.encrypt(user_password: password, owner_password: password)
      doc.write(encrypted_pdf_path.to_s)

      visit edit_template_path(template)
    end

    after do
      FileUtils.rm_f(Rails.root.join('tmp/encrypted-document.pdf'))
    end

    it 'skips the page-limit guard and preserves the password-prompt flow' do
      expect(page).to have_css('#document_dropzone')

      expect do
        accept_prompt(with: password, wait: 10) do
          find('#document_dropzone input[type="file"]', visible: false).attach_file(encrypted_pdf_path)
        end

        page.driver.wait_for_network_idle
      end.to change { template.reload.documents.count }.by(1)

      expect(page).to have_no_css('#page_limit_modal')
    end
  end

  context 'when clicking the preview button' do
    it 'redirects to the template form page' do
      visit edit_template_path(template)
      click_on 'Preview'
      expect(page).to have_current_path("/templates/#{template.id}/form")
    end
  end

  context 'when displaying field name placeholders on the canvas' do
    let(:template) do
      create(:template, account:, author:, attachment_count: 1, only_field_types: []).tap do |record|
        attachment_uuid = record.schema.first['attachment_uuid']
        submitter_uuid = record.submitters.first['uuid']
        shift_option_one_uuid = SecureRandom.uuid
        shift_option_two_uuid = SecureRandom.uuid

        record.update!(
          fields: [
            {
              'uuid' => SecureRandom.uuid,
              'submitter_uuid' => submitter_uuid,
              'name' => 'First Name',
              'type' => 'text',
              'required' => true,
              'preferences' => {},
              'areas' => [
                { 'x' => 0.1, 'y' => 0.1, 'w' => 0.25, 'h' => 0.04, 'attachment_uuid' => attachment_uuid, 'page' => 0 }
              ]
            },
            {
              'uuid' => SecureRandom.uuid,
              'submitter_uuid' => submitter_uuid,
              'name' => '',
              'type' => 'text',
              'required' => true,
              'preferences' => {},
              'areas' => [
                { 'x' => 0.1, 'y' => 0.2, 'w' => 0.25, 'h' => 0.04, 'attachment_uuid' => attachment_uuid, 'page' => 0 }
              ]
            },
            {
              'uuid' => SecureRandom.uuid,
              'submitter_uuid' => submitter_uuid,
              'name' => 'Company Name',
              'type' => 'text',
              'default_value' => 'Acme Corp',
              'required' => true,
              'preferences' => {},
              'areas' => [
                { 'x' => 0.1, 'y' => 0.3, 'w' => 0.25, 'h' => 0.04, 'attachment_uuid' => attachment_uuid, 'page' => 0 }
              ]
            },
            {
              'uuid' => SecureRandom.uuid,
              'submitter_uuid' => submitter_uuid,
              'name' => 'Former location resided in',
              'type' => 'text',
              'required' => true,
              'preferences' => {},
              'areas' => [
                { 'x' => 0.1, 'y' => 0.4, 'w' => 0.1, 'h' => 0.04, 'attachment_uuid' => attachment_uuid, 'page' => 0 }
              ]
            },
            {
              'uuid' => SecureRandom.uuid,
              'submitter_uuid' => submitter_uuid,
              'name' => 'Start Date',
              'type' => 'date',
              'required' => true,
              'preferences' => { 'format' => 'DD/MM/YYYY' },
              'areas' => [
                { 'x' => 0.1, 'y' => 0.5, 'w' => 0.25, 'h' => 0.04, 'attachment_uuid' => attachment_uuid, 'page' => 0 }
              ]
            },
            {
              'uuid' => SecureRandom.uuid,
              'submitter_uuid' => submitter_uuid,
              'name' => 'Employee Signature',
              'type' => 'signature',
              'required' => true,
              'preferences' => {},
              'areas' => [
                { 'x' => 0.1, 'y' => 0.6, 'w' => 0.25, 'h' => 0.05, 'attachment_uuid' => attachment_uuid, 'page' => 0 }
              ]
            },
            {
              'uuid' => SecureRandom.uuid,
              'submitter_uuid' => submitter_uuid,
              'name' => 'SSN Digits',
              'type' => 'cells',
              'required' => true,
              'preferences' => {},
              'areas' => [
                {
                  'x' => 0.5, 'y' => 0.1, 'w' => 0.25, 'h' => 0.04, 'cell_w' => 0.05,
                  'attachment_uuid' => attachment_uuid, 'page' => 0
                }
              ]
            },
            {
              'uuid' => SecureRandom.uuid,
              'submitter_uuid' => submitter_uuid,
              'name' => 'Employment Type',
              'type' => 'radio',
              'required' => true,
              'preferences' => {},
              'options' => [
                { 'value' => 'Full-time', 'uuid' => SecureRandom.uuid },
                { 'value' => 'Part-time', 'uuid' => SecureRandom.uuid }
              ],
              'areas' => [
                { 'x' => 0.5, 'y' => 0.2, 'w' => 0.25, 'h' => 0.04, 'attachment_uuid' => attachment_uuid, 'page' => 0 }
              ]
            },
            {
              'uuid' => SecureRandom.uuid,
              'submitter_uuid' => submitter_uuid,
              'name' => 'Agree to Terms',
              'type' => 'checkbox',
              'required' => true,
              'preferences' => {},
              'areas' => [
                { 'x' => 0.5, 'y' => 0.3, 'w' => 0.05, 'h' => 0.04, 'attachment_uuid' => attachment_uuid, 'page' => 0 }
              ]
            },
            {
              'uuid' => SecureRandom.uuid,
              'submitter_uuid' => submitter_uuid,
              'name' => 'Preferred Shift',
              'type' => 'radio',
              'required' => true,
              'preferences' => {},
              'options' => [
                { 'value' => 'Morning', 'uuid' => shift_option_one_uuid },
                { 'value' => 'Evening', 'uuid' => shift_option_two_uuid }
              ],
              'areas' => [
                {
                  'x' => 0.5, 'y' => 0.4, 'w' => 0.05, 'h' => 0.04,
                  'option_uuid' => shift_option_one_uuid, 'attachment_uuid' => attachment_uuid, 'page' => 0
                },
                {
                  'x' => 0.6, 'y' => 0.4, 'w' => 0.05, 'h' => 0.04,
                  'option_uuid' => shift_option_two_uuid, 'attachment_uuid' => attachment_uuid, 'page' => 0
                }
              ]
            }
          ]
        )
      end
    end

    def area_container(top:, left:)
      find(".field-area-container[style*='top: #{top}; left: #{left}']")
    end

    it 'displays field names on the edit canvas, honors exclusions and default values, and clips long names' do
      visit edit_template_path(template)

      within('#pages_container') do
        {
          'First Name' => { top: '10%', left: '10%' },
          'Start Date' => { top: '50%', left: '10%' },
          'Employee Signature' => { top: '60%', left: '10%' },
          'SSN Digits' => { top: '10%', left: '50%' },
          'Employment Type' => { top: '20%', left: '50%' }
        }.each do |name, coords|
          container = area_container(**coords)
          expect(container).to have_css('.field-area', text: name)
          expect(container).to have_no_css('.field-area svg')
          expect(container).to have_css(":scope > div[title='#{name}']")
        end

        unnamed_container = area_container(top: '20%', left: '10%')
        expect(unnamed_container).to have_css('.field-area', text: 'Text Field 2')
        expect(unnamed_container).to have_no_css('.field-area svg')
        expect(unnamed_container.find('.field-area')[:class]).to include('!bg-yellow-200')
        expect(unnamed_container).to have_css(":scope > div[title='Text Field 2']")

        checkbox_container = area_container(top: '30%', left: '50%')
        expect(checkbox_container).to have_css('.field-area svg')
        expect(checkbox_container.find('.field-area')).to have_no_text('Agree to Terms')
        expect(checkbox_container).to have_no_css(':scope > div[title]')

        %w[50% 60%].each do |left|
          option_container = area_container(top: '40%', left:)
          expect(option_container).to have_css('.field-area svg')
          expect(option_container.find('.field-area')).to have_no_text('Preferred Shift')
          expect(option_container).to have_no_css(':scope > div[title]')
        end

        default_value_container = area_container(top: '30%', left: '10%')
        expect(default_value_container).to have_css('.field-area', text: 'Acme Corp')
        expect(default_value_container.find('.field-area')).to have_no_text('Company Name')
        expect(default_value_container).to have_no_css(':scope > div[title]')

        long_name_container = area_container(top: '40%', left: '10%')
        expect(long_name_container).to have_css('.field-area', text: 'Former location resided in')
        expect(long_name_container).to have_css(":scope > div[title='Former location resided in']")

        overflow_styles = page.evaluate_script(<<~JS)
          (() => {
            const container = document.querySelector("#pages_container .field-area-container[style*='top: 40%; left: 10%']");
            const area = container.querySelector('.field-area');
            return {
              container: window.getComputedStyle(container).overflow,
              area: window.getComputedStyle(area).overflow
            };
          })()
        JS
        expect(overflow_styles).to eq('container' => 'visible', 'area' => 'hidden')
      end
    end

    it 'supports inline default-value editing round-trip and live rename on the edit canvas' do
      visit edit_template_path(template)

      within('#pages_container') do
        text_container = area_container(top: '10%', left: '10%')
        text_container.find(":scope > div[title='First Name']").double_click

        editable = text_container.find('.field-area [contenteditable="true"]')
        expect(page.evaluate_script('document.activeElement.getAttribute("contenteditable")')).to eq('true')

        editable.send_keys('Jane Doe', :enter)
        page.driver.wait_for_network_idle

        expect(text_container).to have_css('.field-area', text: 'Jane Doe')
        expect(text_container.find('.field-area')).to have_no_text('First Name')
        expect(text_container).to have_no_css(':scope > div[title]')

        text_container
          .find(':scope > div.absolute.top-0.bottom-0.right-0.left-0:not(.pointer-events-none)')
          .double_click

        editable = text_container.find('.field-area [contenteditable="true"]')
        expect(page.evaluate_script('document.activeElement.getAttribute("contenteditable")')).to eq('true')

        editable.send_keys(*Array.new('Jane Doe'.length, :backspace), :enter)
        page.driver.wait_for_network_idle

        expect(text_container).to have_css('.field-area', text: 'First Name')
        expect(text_container).to have_css(":scope > div[title='First Name']")

        date_container = area_container(top: '50%', left: '10%')
        date_container.find(":scope > div[title='Start Date']").click

        name_input = date_container.find('.field-area-controls [contenteditable="true"]')
        name_input.click
        page.evaluate_script('window.getSelection().selectAllChildren(document.activeElement)')
        name_input.send_keys('Hire Date', :enter)
        page.driver.wait_for_network_idle

        expect(date_container).to have_css('.field-area', text: 'Hire Date')
        expect(date_container).to have_css(":scope > div[title='Hire Date']")
      end
    end

    it 'displays field names and hover tooltips on the read-only preview canvas' do
      visit template_preview_path(template)

      expect(page).to have_css('template-builder[data-editable="false"]')

      within('#pages_container') do
        {
          'First Name' => { top: '10%', left: '10%' },
          'Text Field 2' => { top: '20%', left: '10%' },
          'Former location resided in' => { top: '40%', left: '10%' },
          'Start Date' => { top: '50%', left: '10%' },
          'Employee Signature' => { top: '60%', left: '10%' },
          'SSN Digits' => { top: '10%', left: '50%' },
          'Employment Type' => { top: '20%', left: '50%' }
        }.each do |name, coords|
          container = area_container(**coords)
          expect(container).to have_css('.field-area', text: name)
          expect(container).to have_no_css('.field-area svg')
          expect(container).to have_css(":scope > div[title='#{name}']")
        end

        checkbox_container = area_container(top: '30%', left: '50%')
        expect(checkbox_container).to have_css('.field-area svg')
        expect(checkbox_container).to have_no_css(':scope > div[title]')

        option_container = area_container(top: '40%', left: '50%')
        expect(option_container).to have_css('.field-area svg')
        expect(option_container).to have_no_css(':scope > div[title]')

        default_value_container = area_container(top: '30%', left: '10%')
        expect(default_value_container).to have_css('.field-area', text: 'Acme Corp')
        expect(default_value_container).to have_no_css(':scope > div[title]')
      end
    end

    it 'scales and clips field name placeholders cleanly on mobile and wide viewports' do
      original_size = page.current_window.size
      visit edit_template_path(template)

      expect(page).to have_css('#pages_container .field-area', text: 'First Name')

      {
        [375, 812] => '4.5px',
        [1920, 1080] => '12px'
      }.each do |(width, height), expected_font_size|
        page.current_window.resize_to(width, height)

        metrics = page.evaluate_script(<<~JS)
          (() => {
            const container = document.querySelector("#pages_container .field-area-container[style*='top: 40%; left: 10%']");
            const area = container.querySelector('.field-area');
            const label = area.querySelector('span.truncate');
            const areaRect = area.getBoundingClientRect();
            const labelRect = label.getBoundingClientRect();
            return {
              fontSize: window.getComputedStyle(label).fontSize,
              truncated: label.scrollWidth > label.clientWidth,
              withinBounds: labelRect.right <= areaRect.right + 0.5 && labelRect.bottom <= areaRect.bottom + 0.5
            };
          })()
        JS

        expect(metrics).to eq(
          'fontSize' => expected_font_size,
          'truncated' => true,
          'withinBounds' => true
        )
      end
    ensure
      page.current_window.resize_to(*original_size) if original_size
    end
  end
end
