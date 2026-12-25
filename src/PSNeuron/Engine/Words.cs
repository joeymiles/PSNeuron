// Turns text into numbers, because numbers are all a network can work with.
using System;
using System.Collections.Generic;
using System.Linq;
using System.Text;

namespace PSNeuron
{
    public static class Words
    {
        /// <summary>
        /// The words of a report, in lower case. Numbers are left out: a date or an address
        /// says nothing about the cause that would hold for the next report.
        /// </summary>
        public static string[] OfReport(string text)
        {
            var found = new List<string>();
            var word = new StringBuilder();
            foreach (char c in (text ?? "").ToLowerInvariant() + " ")
            {
                if (char.IsLetter(c)) { word.Append(c); continue; }
                // "won't" and "doesn't" stay one word.
                if ((c == '\'' || c == '\u2019') && word.Length > 0) { word.Append('\''); continue; }
                string done = word.ToString().TrimEnd('\'');
                if (done.Length > 1) found.Add(done);
                word.Clear();
            }
            return found.ToArray();
        }

        /// <summary>The words of running text, with full stops and commas as words of their own.</summary>
        public static string[] OfText(string text)
        {
            var found = new List<string>();
            var word = new StringBuilder();
            foreach (char c in (text ?? "").ToLowerInvariant() + " ")
            {
                if (char.IsLetterOrDigit(c) || ((c == '\'' || c == '\u2019' || c == '-') && word.Length > 0)) { word.Append(c == '\u2019' ? '\'' : c); continue; }
                if (word.Length > 0) found.Add(word.ToString().TrimEnd('\'', '-'));
                word.Clear();
                if (c == '.' || c == '!' || c == '?') found.Add(".");
                else if (c == ',') found.Add(",");
            }
            return found.ToArray();
        }

        /// <summary>One input per known word: 1 if the report has it, 0 if not.</summary>
        public static float[] Mark(string[] words, Dictionary<string, int> known)
        {
            var row = new float[known.Count];
            foreach (string w in words) { int i; if (known.TryGetValue(w, out i)) row[i] = 1; }
            return row;
        }

        /// <summary>
        /// One block of inputs per place, oldest word first, with a single 1 in each block for the
        /// word at that place. A place before the start, or with an unknown word, stays all 0.
        /// </summary>
        public static float[] MarkPlaces(IList<string> words, int end, int places, Dictionary<string, int> known)
        {
            var row = new float[places * known.Count];
            for (int p = 0; p < places; p++)
            {
                int at = end - places + p, i;
                if (at >= 0 && at < words.Count && known.TryGetValue(words[at], out i)) row[p * known.Count + i] = 1;
            }
            return row;
        }

        /// <summary>
        /// How much each input that is on speaks for one answer: take it away, ask again, and see how
        /// far the answer's odds fall. Above 0 it speaks for the answer, below 0 against it.
        /// </summary>
        public static float[] Clues(FastNetwork net, float[] input, int answer)
        {
            var clues = new float[input.Length];
            double all = Odds(net.Predict(input)[answer]);
            var without = (float[])input.Clone();
            for (int i = 0; i < input.Length; i++)
            {
                if (input[i] == 0) continue;
                without[i] = 0;
                clues[i] = (float)(all - Odds(net.Predict(without)[answer]));
                without[i] = input[i];
            }
            net.Predict(input);
            return clues;
        }

        static double Odds(double share)
        {
            share = Math.Clamp(share, 1e-6, 1 - 1e-6);
            return Math.Log(share / (1 - share));
        }

        /// <summary>
        /// Lays rows with many numbers out on a flat map, so that rows that are alike lie close together.
        /// It keeps the two directions in which the rows differ most (principal components).
        /// The last value says how to place other rows: middle, direction across, direction up.
        /// </summary>
        public static float[][] Flatten(float[][] rows, float[][] earlier)
        {
            int size = rows[0].Length;
            var middle = new float[size];
            foreach (var r in rows) for (int i = 0; i < size; i++) middle[i] += r[i] / rows.Length;
            var ways = new float[2][];
            for (int k = 0; k < 2; k++)
            {
                // Starting from the previous picture's directions keeps the map from flipping while it trains.
                var way = new float[size];
                for (int i = 0; i < size; i++) way[i] = earlier != null && earlier[k + 1].Length == size ? earlier[k + 1][i] : (float)Math.Sin(1 + i * (k + 1.7));
                for (int round = 0; round < 30; round++)
                {
                    var next = new float[size];
                    foreach (var r in rows)
                    {
                        float along = 0;
                        for (int i = 0; i < size; i++) along += (r[i] - middle[i]) * way[i];
                        for (int i = 0; i < size; i++) next[i] += along * (r[i] - middle[i]);
                    }
                    if (k == 1) { float same = Along(next, ways[0]); for (int i = 0; i < size; i++) next[i] -= same * ways[0][i]; }
                    float length = (float)Math.Sqrt(Along(next, next));
                    if (length < 1e-12f) break;
                    for (int i = 0; i < size; i++) way[i] = next[i] / length;
                }
                ways[k] = way;
            }
            return new[] { middle, ways[0], ways[1] };
        }

        static float Along(float[] a, float[] b) { float s = 0; for (int i = 0; i < a.Length; i++) s += a[i] * b[i]; return s; }

        /// <summary>Places rows on the map that Flatten made: across and up for each.</summary>
        public static float[][] Place(float[][] rows, float[][] map)
        {
            return rows.Select(r => new[] { r.Select((v, i) => (v - map[0][i]) * map[1][i]).Sum(), r.Select((v, i) => (v - map[0][i]) * map[2][i]).Sum() }).ToArray();
        }

        /// <summary>What the last layer before the answer said for each row. Without hidden layers, the inputs.</summary>
        public static float[][] Inside(FastNetwork net, float[][] rows)
        {
            return rows.Select(r => { net.Predict(r); var said = net.GetValues(); return said[said.Length - 2]; }).ToArray();
        }

        /// <summary>
        /// Picks a word by its share, like drawing from a hat with more tickets for likely words.
        /// Daring 0 always takes the likeliest. 1 uses the shares as they are.
        /// </summary>
        public static int Pick(float[] shares, double daring, Random random)
        {
            if (daring <= 0) return FastNetwork.Largest(shares);
            var tickets = shares.Select(s => Math.Pow(Math.Max(s, 1e-12), 1 / daring)).ToArray();
            double at = random.NextDouble() * tickets.Sum();
            for (int i = 0; i < tickets.Length; i++) { at -= tickets[i]; if (at <= 0) return i; }
            return FastNetwork.Largest(shares);
        }
    }
}
