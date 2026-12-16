defmodule Thumbnex.ExtractFrame do
  @moduledoc """
  Extracts single frames or multi-frame GIFs from video and image files using FFmpeg.
  """

  alias Thumbnex.Animations

  import FFmpex
  use FFmpex.Options

  @doc """
  Extract a single frame from the input file.

  Specify the time offset in seconds (0 for still images).

  Returns a tuple with :ok and the path of the single frame image file or :error and cmd output and exit status

  Options:

  * `:output_path` - Where to store the resulting file. Defaults to temporary file.
  * `:output_ext` - File extension for output. Ignored if `:output_path` is set. Defaults to `".png"`.
  """
  @spec single_frame(
          file_path :: binary(),
          time_offset_seconds :: number(),
          opts :: keyword()
        ) ::
          {:ok, binary()} | {:error, {binary(), exit_status :: non_neg_integer}}
  def single_frame(file_path, time_offset_seconds, opts \\ []) do
    output = output(opts, ".png")

    run(file_path, output, fn command ->
      command
      |> add_file_option(option_ss(time_offset_seconds))
      |> add_file_option(option_vframes(1))
    end)
  end

  @doc """
  Extract multiple frames from the input file.
  Specify the number of frames, and the frames per second, to output.

  Returns a tuple with :ok and the path of the output file (a single file containing multiple frames) or :error and the cmd output and exit status

  Options:

  * `:output_path` - Where to store the resulting file. Defaults to temporary file.
  * `:output_ext` - File extension for output. Ignored if `:output_path` is set. Defaults to `".gif"`.
  """
  @spec multiple_frames(
          file_path :: binary(),
          frame_count :: non_neg_integer(),
          fps :: non_neg_integer(),
          opts :: keyword()
        ) ::
          {:ok, binary()} | {:error, {binary(), exit_status :: non_neg_integer}} | FFprobe.error()
  def multiple_frames(file_path, frame_count, fps, opts \\ []) when is_number(frame_count) and is_number(fps) do
    output = output(opts, ".gif")

    Animations.duration(file_path)
    |> case do
      {:ok, original_duration} ->
        run(file_path, output, fn command ->
          command
          |> add_file_option(option_vframes(frame_count))
          |> add_frame_spacing(original_duration, frame_count, fps)
        end)

      res ->
        res
    end
  end

  defp output(opts, default_ext) do
    case Keyword.fetch(opts, :output_path) do
      {:ok, output_path} -> {output_path, :keep_on_error}
      :error -> {temporary_file(Keyword.get(opts, :output_ext, default_ext)), :remove_on_error}
    end
  end

  defp run(file_path, {output_path, on_error}, add_options) do
    command =
      new_command()
      |> add_global_option(option_abort_on("empty_output"))
      |> add_input_file(file_path)
      |> add_output_file(output_path)
      |> add_options.()

    case execute(command) do
      {:ok, _} ->
        {:ok, output_path}

      error ->
        if on_error == :remove_on_error, do: File.rm(output_path)
        error
    end
  end

  # Guard against still image (no duration) and frame count 0 (divide by zero)
  defp add_frame_spacing(command, duration, frame_count, fps)
       when is_number(duration) and duration > 0 and frame_count != 0 do
    # use setpts filter to prevent output FPS from influencing which input frames are chosen
    secs_per_frame = duration / frame_count
    add_file_option(command, option_vf("setpts=PTS/#{secs_per_frame}/#{fps},fps=#{fps}"))
  end

  defp add_frame_spacing(command, _no_duration, _frame_count, _fps), do: command

  defp temporary_file(ext) do
    random = :crypto.strong_rand_bytes(16) |> :binary.decode_unsigned()
    Path.join(System.tmp_dir(), "thumbnex-#{random}#{ext}")
  end
end
