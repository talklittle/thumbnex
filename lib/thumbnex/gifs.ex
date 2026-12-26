defmodule Thumbnex.Gifs do
  @moduledoc """
  GIF helpers built on ImageMagick: duration lookup and output size optimization.
  """

  # List these formats here, because "convert -list format" omits them although ImageMagick writes them
  @unlisted_formats ["dib", "pm", "tif"]

  @doc """
  Return the GIF duration in seconds.
  """
  @spec duration(gif_path :: binary()) :: float()
  def duration(gif_path) do
    {result, 0} = System.cmd(identify_path(), ["-format", "%T\\n", path_argument(gif_path)])

    centiseconds =
      Enum.reduce(String.split(result), 0, fn x, acc ->
        String.to_integer(String.trim(x)) + acc
      end)

    centiseconds / 100
  end

  @doc """
  Add ImageMagick options that reduce the size of an animated GIF.
  """
  @spec optimize_mogrify_image(Mogrify.Image.t()) :: Mogrify.Image.t()
  def optimize_mogrify_image(image) do
    image
    |> Mogrify.custom("fuzz", "10%")
    |> Mogrify.custom("layers", "Optimize")
  end

  @doc false
  @spec output_path?(output_path :: binary()) :: boolean()
  def output_path?(output_path) do
    # Ignore a compression extension, because ImageMagick takes the format of "out.jpg.gz" from the "jpg"
    uncompressed_path = String.replace(output_path, ~r/\.(gz|z|bz2)\z/i, "")

    case uncompressed_path |> Path.extname() |> String.downcase() do
      "" -> true
      ".gif" -> true
      # Accept an unknown extension such as "tmp", because ImageMagick then keeps the format of its input, a GIF
      "." <> other -> not known_format?(other)
    end
  end

  defp known_format?(extension) when extension in @unlisted_formats, do: true

  defp known_format?(extension) do
    %{buffer: table} = %Mogrify.Image{} |> Mogrify.custom("list", "format") |> Mogrify.create(buffer: true)

    # Match a whole row such as "  JPG* JPEG  rw-  Joint Photographic...", so that a word in a description does not
    # count as a format. Make the module column ("JPEG") optional, because an ImageMagick built without loadable
    # modules omits that column.
    table =~ ~r/^ *#{Regex.escape(extension)}\*? +(?:\S+ +)?[r-][w-][+-] /im
  rescue
    # Return true if ImageMagick fails, because the caller then uses full frames, which are correct for every format
    MatchError -> true
  end

  # Prefix with "./" so ImageMagick reads a path that starts with "-" or "+" as a file, not an option
  defp path_argument("-" <> _ = path), do: "./" <> path
  defp path_argument("+" <> _ = path), do: "./" <> path
  defp path_argument(path), do: path

  defp identify_path do
    Application.get_env(:thumbnex, :identify_path, "identify")
  end
end
