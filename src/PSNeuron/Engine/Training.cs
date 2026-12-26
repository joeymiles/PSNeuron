// The choices around the basic training step: how a correction becomes a step, how many
// examples share one, and what keeps a network from memorizing. All of them are off to begin with.
using System;
using System.Collections.Generic;

namespace PSNeuron
{
    public sealed class TrainingOptions
    {
        /// <summary>Plain, Momentum or Adam. With weight decay, Adam becomes what is known as AdamW.</summary>
        public string Method { get; set; }
        /// <summary>How many examples share one step. 0 means all of them.</summary>
        public int BatchSize { get; set; }
        /// <summary>Steady, Cosine (slows down along half a cosine wave) or Warmup (speeds up first, then does the same).</summary>
        public string Schedule { get; set; }
        /// <summary>How many epochs the schedule takes. Afterwards the rate stays at its lowest.</summary>
        public int ScheduleEpochs { get; set; }
        /// <summary>Each step also pulls every weight this share (times the learning rate) towards 0. Biases are left alone.</summary>
        public float WeightDecay { get; set; }
        /// <summary>The share of hidden neurons that sit out each example.</summary>
        public float Dropout { get; set; }
        /// <summary>Corrections longer than this, over all weights together, are shortened to it. 0 means no limit.</summary>
        public float ClipAt { get; set; }
        /// <summary>Xavier, He (a range made for ReLU, in the hidden layers) or Zero. Used when the weights are drawn.</summary>
        public string Start { get; set; }

        public TrainingOptions() { Method = "Plain"; BatchSize = 1; Schedule = "Steady"; ScheduleEpochs = 100; Start = "Xavier"; }

        public TrainingOptions Clone() { return (TrainingOptions)MemberwiseClone(); }

        /// <summary>True when every step is the basic one: one example, one plain nudge.</summary>
        public bool IsPlain { get { return Method == "Plain" && BatchSize == 1 && Schedule == "Steady" && WeightDecay == 0 && Dropout == 0 && ClipAt == 0; } }

        /// <summary>The same text for the same choices, for comparing two of them.</summary>
        public string Key
        {
            get
            {
                return string.Join("|", Method, BatchSize, Schedule == "Steady" ? Schedule : Schedule + ScheduleEpochs,
                    WeightDecay.ToString("R"), Dropout.ToString("R"), ClipAt.ToString("R"), Start);
            }
        }

        static string Pick(string name, string value, params string[] allowed)
        {
            foreach (string a in allowed) if (string.Equals(a, value, StringComparison.OrdinalIgnoreCase)) return a;
            throw new ArgumentException(name + " can be " + string.Join(", ", allowed) + ", not " + value + ".");
        }

        internal void Check()
        {
            Method = Pick("Method", Method, "Plain", "Momentum", "Adam");
            Schedule = Pick("Schedule", Schedule, "Steady", "Cosine", "Warmup");
            Start = Pick("Start", Start, "Xavier", "He", "Zero");
            if (BatchSize < 0) throw new ArgumentException("BatchSize can't be below 0.");
            if (ScheduleEpochs < 1) throw new ArgumentException("ScheduleEpochs must be at least 1.");
            if (!(WeightDecay >= 0 && WeightDecay <= 1)) throw new ArgumentException("WeightDecay must be from 0 to 1.");
            if (!(Dropout >= 0 && Dropout < 0.95f)) throw new ArgumentException("Dropout must be from 0 to below 0.95.");
            if (!(ClipAt >= 0)) throw new ArgumentException("ClipAt can't be below 0.");
        }

        const double WarmupShare = 0.1, Lowest = 0.01;

        /// <summary>What the learning rate is multiplied by, from 0 (the schedule begins) to 1 (it is over).</summary>
        public double RateFactor(double progress)
        {
            if (Schedule == "Steady") return 1;
            double p = Math.Clamp(progress, 0, 1);
            if (Schedule == "Warmup")
            {
                if (p < WarmupShare) return Math.Max(Lowest, p / WarmupShare);
                p = (p - WarmupShare) / (1 - WarmupShare);
            }
            return Lowest + (1 - Lowest) * 0.5 * (1 + Math.Cos(Math.PI * p));
        }
    }

    /// <summary>
    /// Early stopping: after each epoch it looks at examples the network doesn't learn from. When they
    /// haven't improved for a while, training stops and the best weights come back.
    /// </summary>
    public sealed class EarlyStop
    {
        public Dataset Check { get; private set; }
        public int Patience { get; private set; }
        public double Best { get; private set; }
        public int BestEpoch { get; private set; }
        public bool Stopped { get; private set; }
        /// <summary>The loss on the check examples after each epoch.</summary>
        public List<double> History { get; private set; }
        float[][] bestWeights;
        int stale;

        public EarlyStop(Dataset check, int patience)
        {
            if (check == null || patience < 1) throw new ArgumentException("Early stopping needs check examples and a patience of at least 1.");
            Check = check; Patience = patience; Best = double.MaxValue; History = new List<double>();
        }

        /// <summary>Lets training go on after a stop, for as long as the patience lasts again.</summary>
        public void GoOn() { Stopped = false; stale = 0; }

        internal bool Look(FastNetwork net)
        {
            double loss = net.Loss(Check);
            History.Add(loss);
            if (loss < Best) { Best = loss; BestEpoch = net.Epoch; bestWeights = net.CloneWeights(); stale = 0; }
            else stale++;
            if (stale < Patience) return false;
            if (bestWeights != null) net.RestoreWeights(bestWeights);
            Stopped = true;
            return true;
        }
    }
}
