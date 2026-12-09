module Api
  module V1
    module Admin
      # Perguntas do perfil na Central (tela "Perfil e prompts"). Ver ProfileQuestion.
      #   GET   /api/v1/admin/prompts
      #   POST  /api/v1/admin/prompts      { prompt: { text, category, gold_only, active } }
      #   PATCH /api/v1/admin/prompts/:id  (id = id da linha em profile_questions ou a chave)
      class PromptsController < BaseController
        def index
          answers = ProfilePrompt.unscoped.group(:question_key).count
          replies = Message.column_names.include?("prompt_key") ? Message.where.not(prompt_key: nil).group(:prompt_key).count : {}

          prompts = ProfileQuestion.catalog.map do |question|
            total = answers[question[:key]].to_i
            { id: question[:record]&.id || question[:key], key: question[:key], text: question[:text],
              category: question[:category], gold_only: question[:gold_only], active: question[:active],
              answers_count: total, reply_rate: pct(replies[question[:key]].to_i, total, 0) }
          end
          render json: { prompts: prompts }
        end

        def create
          data = prompt_params
          text = data[:text].to_s.strip
          return render(json: { error: "Escreva a pergunta." }, status: :unprocessable_entity) if text.empty?

          key = unique_key(text)
          question = ProfileQuestion.new(key: key, text: text, category: data[:category].presence || "Personalidade",
                                         gold_only: bool(data[:gold_only]), active: data.key?(:active) ? bool(data[:active]) : true,
                                         position: ProfileQuestion.catalog.size)
          if question.save
            audit!("prompt_created", question, text: text)
            render json: { prompt: { id: question.id, key: key, text: text, category: question.category, gold_only: question.gold_only, active: question.active, answers_count: 0, reply_rate: 0 } }, status: :created
          else
            render_errors(question)
          end
        end

        def update
          entry = ProfileQuestion.catalog.find { |q| q[:record]&.id.to_s == params[:id].to_s || q[:key] == params[:id].to_s }
          return api_not_found("Pergunta não encontrada.") unless entry

          question = entry[:record] || ProfileQuestion.new(key: entry[:key], text: entry[:text], category: entry[:category],
                                                           gold_only: entry[:gold_only], active: entry[:active], position: entry[:position])
          data = prompt_params
          question.text      = data[:text].to_s.strip if data[:text].present?
          question.category  = data[:category] if data[:category].present?
          question.gold_only = bool(data[:gold_only]) if data.key?(:gold_only)
          question.active    = bool(data[:active]) if data.key?(:active)
          if question.save
            audit!("prompt_updated", question, key: question.key, changes: data.to_h)
            render json: { prompt: { id: question.id, key: question.key, text: question.text, category: question.category, gold_only: question.gold_only, active: question.active } }
          else
            render_errors(question)
          end
        end

        private

        def prompt_params
          params.require(:prompt).permit(:text, :category, :gold_only, :active)
        end

        def bool(value)
          ActiveModel::Type::Boolean.new.cast(value) == true
        end

        def unique_key(text)
          base = I18n.transliterate(text).downcase.gsub(/[^a-z0-9]+/, "_").gsub(/\A_|_\z/, "").first(30).presence || "pergunta"
          taken = ProfileQuestion.catalog.map { |q| q[:key] }
          key = base
          index = 2
          while taken.include?(key)
            key = "#{base}_#{index}"
            index += 1
          end
          key
        end
      end
    end
  end
end
