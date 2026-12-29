module Api
  module V1
    module Admin
      # Tela Editar site da Central (grupo Site, etapa 5 do painel ADM 2). Papel: dono ou
      # "conteúdo" (área siteedit). Toda mudança vai para o registro de ações (audit!).
      #
      #   GET    /api/v1/admin/site                 padrões, limites, rascunho, publicado e mídias
      #   PUT    /api/v1/admin/site/draft           { content, note }  salva o rascunho
      #   DELETE /api/v1/admin/site/draft           descarta o rascunho
      #   POST   /api/v1/admin/site/preview         { version_id? }  link da prévia (2 horas)
      #   POST   /api/v1/admin/site/publish         { note }  publica o rascunho
      #   GET    /api/v1/admin/site/history         versões publicadas: quem, quando, o que mudou
      #   POST   /api/v1/admin/site/restore/:id     volta a uma versão (vira a publicada)
      #   POST   /api/v1/admin/site/assets          multipart: file, kind (image|video), poster, width, height
      #
      # Sem as tabelas (SQL da migration 20261229190000 ainda não rodado): 503 com o aviso;
      # a página inicial segue com os textos de sempre.
      class SiteController < BaseController
        before_action :require_tables!

        def show
          draft = SiteVersion.draft
          current = SiteVersion.current
          render json: {
            available: true,
            defaults: SiteContent.defaults,
            limits: SiteContent.limits,
            default_images: SiteContent::DEFAULT_IMAGES.transform_values { |a| ActionController::Base.helpers.asset_path(a) },
            sections: SiteContent::SECTIONS.map { |key, label| { key: key, label: label } },
            placeholders: SiteContent::PLACEHOLDERS.map { |key, label| { key: key, label: label, value: SiteContent.placeholder_value(key) } },
            content: SiteContent.merged((draft || current)&.content || {}),
            draft: draft && version_json(draft),
            published: current && version_json(current),
            assets: SiteAsset.with_attached_file.with_attached_poster.order(id: :desc).limit(60).map(&:as_json_for_admin),
            rules: { image_max_mb: SiteAsset::IMAGE_MAX / 1.megabyte, video_max_mb: SiteAsset::VIDEO_MAX / 1.megabyte,
                     screen: { width: SiteAsset::SCREEN_WIDTH, height: SiteAsset::SCREEN_HEIGHT }, min_width: SiteAsset::MIN_WIDTH }
          }
        end

        def save_draft
          content = SiteContent.sanitize(params[:content])
          before = (SiteVersion.draft || SiteVersion.current)&.content || {}
          draft = SiteVersion.save_draft!(content, current_api_user, note: params[:note])
          changes = SiteContent.changed_paths(before, content)
          audit!("site_draft_saved", draft.id, mudou: changes.first(30), total: changes.size)
          render json: { draft: version_json(draft), content: SiteContent.merged(content) }
        end

        def discard_draft
          draft = SiteVersion.draft
          return render(json: { error: "Não há rascunho." }, status: :not_found) unless draft

          draft.destroy!
          audit!("site_draft_discarded", draft.id)
          current = SiteVersion.current
          render json: { ok: true, content: SiteContent.merged(current&.content || {}) }
        end

        def preview
          version = params[:version_id].present? ? SiteVersion.find_by(id: params[:version_id]) : (SiteVersion.draft || SiteVersion.current)
          return render(json: { error: "Salve um rascunho antes da prévia." }, status: :unprocessable_entity) unless version

          audit!("site_preview_opened", version.id, status: version.status)
          render json: { url: "/?site_preview=#{CGI.escape(SiteContent.preview_token(version))}", version_id: version.id, expires_in: 7200 }
        end

        def publish
          draft = SiteVersion.draft
          return render(json: { error: "Não há rascunho para publicar." }, status: :unprocessable_entity) unless draft

          if (problem = SiteContent.render_error(draft.content))
            return render(json: { error: "O rascunho não abriu na página e não foi publicado. Detalhe: #{problem}" }, status: :unprocessable_entity)
          end

          previous = SiteVersion.current
          version = SiteVersion.publish!(current_api_user, note: params[:note])
          changes = SiteContent.changed_paths(previous&.content || {}, version.content)
          audit!("site_published", version.id, mudou: changes.first(30), total: changes.size, nota: version.note)
          render json: { published: version_json(version) }
        rescue SiteVersion::NothingToPublish
          render json: { error: "Não há rascunho para publicar." }, status: :unprocessable_entity
        end

        def history
          versions = SiteVersion.history.includes(:published_by).limit(40).to_a
          older = versions.drop(1) + [ nil ]
          render json: {
            versions: versions.zip(older).map do |version, prev|
              changes = SiteContent.changed_paths(prev&.content || {}, version.content)
              version_json(version).merge(changes: changes.first(40), changes_total: changes.size)
            end
          }
        end

        def restore
          version = SiteVersion.where(status: %w[published archived]).find_by(id: params[:id])
          return render(json: { error: "Versão não encontrada." }, status: :not_found) unless version
          return render(json: { error: "Essa já é a versão publicada." }, status: :unprocessable_entity) if version.published?

          if (problem = SiteContent.render_error(version.content))
            return render(json: { error: "Essa versão não abre mais na página. Detalhe: #{problem}" }, status: :unprocessable_entity)
          end

          restored = SiteVersion.restore!(version, current_api_user)
          audit!("site_restored", restored.id, de_versao: version.id)
          render json: { published: version_json(restored), draft: SiteVersion.draft && version_json(SiteVersion.draft) }
        end

        def upload
          kind = params[:kind].to_s
          return render(json: { error: "Tipo de arquivo inválido." }, status: :unprocessable_entity) unless SiteAsset::KINDS.include?(kind)
          return render(json: { error: "Escolha um arquivo." }, status: :unprocessable_entity) unless params[:file].respond_to?(:original_filename)

          file = params[:file]
          asset = SiteAsset.new(kind: kind, width: params[:width].to_i.nonzero?, height: params[:height].to_i.nonzero?,
                                byte_size: file.size, original_filename: file.original_filename.to_s.first(200),
                                created_by_id: current_api_user.id)
          asset.file.attach(file)
          asset.poster.attach(params[:poster]) if params[:poster].respond_to?(:original_filename)
          return render_errors(asset) unless asset.save

          audit!("site_asset_uploaded", asset.id, tipo: kind, arquivo: asset.original_filename,
                                                 tamanho_kb: (asset.byte_size.to_i / 1024.0).round, largura: asset.width)
          render json: { asset: asset.as_json_for_admin }, status: :created
        end

        private

        def require_tables!
          return if SiteVersion.available?

          render json: { available: false, error: "Rode o SQL da migration 20261229190000 (editar site) no banco. Até lá a página inicial segue com os textos de sempre." },
                 status: :service_unavailable
        end

        def version_json(version)
          { id: version.id, status: version.status, note: version.note,
            updated_at: version.updated_at&.iso8601, published_at: version.published_at&.iso8601,
            updated_by: person(version.updated_by_id), published_by: person(version.published_by_id),
            restored_from_id: version.restored_from_id }
        end

        def person(id)
          return nil unless id

          @people ||= {}
          @people[id] ||= User.find_by(id: id)&.then { |u| { id: u.id, name: u.display_name.presence || u.email.to_s.split("@").first } }
        end
      end
    end
  end
end
