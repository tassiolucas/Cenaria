#pragma once
#include <godot_cpp/classes/object.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/string.hpp>

namespace godot {

/// Grava quadros RGBA num MP4 H.264 com AVAssetWriter.
/// Interface igual à do plugin Android: begin / add_frame / finish retornam "" em caso de sucesso.
class CenariaVideo : public Object {
	GDCLASS(CenariaVideo, Object);

	void *impl = nullptr; // CenariaVideoWriter (Objective-C), guardado com ARC via bridge

protected:
	static void _bind_methods();

public:
	String begin(const String &p_path, int p_width, int p_height, int p_fps, int p_bitrate);
	String add_frame(const PackedByteArray &p_rgba, int p_index);
	String finish();
	/// Assíncrono no iOS: retorna "pending" e emite gallery_saved(error) quando termina.
	String save_to_gallery(const String &p_path);
	/// Segredos no Keychain, só neste aparelho. Texto vazio apaga. Devolve "" ou o erro.
	String secret_set(const String &p_name, const String &p_value);
	String secret_get(const String &p_name);
	/// Seletor de arquivos do iPad (app Arquivos e nuvens). pick_file emite file_picked(path) com uma
	/// cópia temporária ("" se cancelar); export_file grava uma cópia onde a pessoa escolher e emite file_exported(ok).
	void pick_file();
	void export_file(const String &p_path);
	/// Quadros de um vídeo em JPEG (p_dir/00000.jpg, 00001.jpg, …), p_fps por segundo, com o lado maior até
	/// p_max_edge. Assíncrono: emite frames_progress(feitos, total) e, no fim, frames_done(erro).
	void extract_frames(const String &p_path, const String &p_dir, int p_fps, int p_max_edge);

	~CenariaVideo();
};

} // namespace godot
