# Conserta a tabela do Solid Cache (solid_cache_entries) quando ela foi criada à mão
# no banco de produção sem os índices de db/cache_schema.rb. Sem o índice ÚNICO em
# key_hash, todo Rails.cache.write falha com "No unique index found for key_hash".
#
#   bin/rails cache:repair
#
# Seguro: só mexe na tabela de cache (dados descartáveis); não toca em usuários,
# saldos, saques ou pagamentos.
namespace :cache do
  desc "Recria os índices da tabela do Solid Cache (corrige 'No unique index found for key_hash')"
  task repair: :environment do
    unless defined?(SolidCache::Store) && Rails.cache.is_a?(SolidCache::Store)
      puts "Este ambiente não usa o Solid Cache (#{Rails.cache.class.name}). Nada a fazer."
      next
    end

    conn  = SolidCache::Entry.connection
    table = SolidCache::Entry.table_name

    unless conn.table_exists?(table)
      puts "Tabela #{table} não existe — criando conforme db/cache_schema.rb…"
      conn.create_table table do |t|
        t.binary   :key, limit: 1024, null: false
        t.binary   :value, limit: 536_870_912, null: false
        t.datetime :created_at, null: false
        t.integer  :key_hash, limit: 8, null: false
        t.integer  :byte_size, limit: 4, null: false
      end
    end

    indexes = conn.indexes(table)
    unique_ok = indexes.any? { |i| i.columns == [ "key_hash" ] && i.unique }

    if unique_ok
      puts "Índice único em key_hash: já existe."
    else
      # Um índice comum (não único) com o mesmo nome impediria criar o certo
      indexes.select { |i| i.columns == [ "key_hash" ] }.each do |i|
        puts "Removendo índice não único #{i.name}…"
        conn.remove_index table, name: i.name
      end
      # Pode haver chaves repetidas (gravadas sem o índice); cache é descartável
      removed = conn.exec_delete("DELETE FROM #{conn.quote_table_name(table)}")
      puts "Cache esvaziado (#{removed} entradas) para criar o índice único."
      conn.add_index table, :key_hash, unique: true, name: "index_solid_cache_entries_on_key_hash"
      puts "Índice único em key_hash: criado."
    end

    {
      "index_solid_cache_entries_on_byte_size" => [ :byte_size ],
      "index_solid_cache_entries_on_key_hash_and_byte_size" => [ :key_hash, :byte_size ]
    }.each do |name, columns|
      next if conn.index_name_exists?(table, name)

      conn.add_index table, columns, name: name
      puts "Índice #{name}: criado."
    end

    # O Rails guarda em memória os índices que já leu; sem limpar, este processo
    # continuaria achando que o índice não existe. O servidor que já está no ar tem a
    # própria memória: reinicie o serviço depois do conserto.
    conn.schema_cache.clear_data_source_cache!(table)
    SolidCache::Entry.reset_column_information

    Rails.cache.write("cache_repair_check", "ok", expires_in: 1.minute)
    result = Rails.cache.read("cache_repair_check")
    Rails.cache.delete("cache_repair_check")
    puts(result == "ok" ? "Teste de gravação no cache: OK" : "Teste de gravação no cache: FALHOU (leu #{result.inspect})")
  end
end
