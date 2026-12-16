defmodule Thumbnex.Gifs do
  @moduledoc """
  GIF helpers built on ImageMagick: duration lookup and output size optimization.
  """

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

  # Prefix with "./" so ImageMagick reads a path that starts with "-" or "+" as a file, not an option
  defp path_argument("-" <> _ = path), do: "./" <> path
  defp path_argument("+" <> _ = path), do: "./" <> path
  defp path_argument(path), do: path

  defp identify_path do
    Application.get_env(:thumbnex, :identify_path, "identify")
  end
end
