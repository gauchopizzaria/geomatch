import "@hotwired/turbo-rails"; // Turbo Rails para navegação sem recarregar
import "./controllers";        // Carrega os controllers do Stimulus
import "./confetti_animation";
import "./chat_logic";
import "./chat_list_logic";
import "./stories";
import "trix";
import "@rails/actiontext";
import "./push_notifications"; // Importa o arquivo de notificações push
import "./channels/notification_channel"; // Ois em tempo real (número do menu e aba Conexões)
import "./already_liked"; // Banner "Você já deu oi …" (data-already-liked-show e mãozinha do mapa)
import "./live_location"; // Importa o módulo de rastreamento contínuo
import "./app_state"; // Aparelho, versão e permissão de localização + aviso de atualização (itens 2 e 6)
import "./upgrade_modal"; // Leva o #upgrade-modal-container para o <body> (avisos acima da folha de perfil)
import "./map_3d"; // Importa o módulo do mapa 3D (Mapbox GL JS)